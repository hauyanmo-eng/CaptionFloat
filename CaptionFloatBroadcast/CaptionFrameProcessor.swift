import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import QuartzCore
import ReplayKit
import Vision

/// A rectangular area of the visible screen, in percentages measured from the top-left.
struct CaptureRegion: Equatable {
    enum Kind {
        case rightVertical
        case horizontal
    }

    var left: Double
    var top: Double
    var right: Double
    var bottom: Double
    var kind: Kind

    static func == (lhs: CaptureRegion, rhs: CaptureRegion) -> Bool {
        lhs.left == rhs.left && lhs.top == rhs.top && lhs.right == rhs.right && lhs.bottom == rhs.bottom
    }

    static var rightVerticalStrip: CaptureRegion {
        CaptureRegion(
            left: CaptionFloatConfig.rightStripLeftPercent,
            top: CaptionFloatConfig.rightStripTopPercent,
            right: 100,
            bottom: CaptionFloatConfig.rightStripBottomPercent,
            kind: .rightVertical
        )
    }

    static var bottomBand: CaptureRegion {
        CaptureRegion(left: 0, top: CaptionFloatConfig.bottomBandTopPercent, right: 100, bottom: 100, kind: .horizontal)
    }

    static func customBand(_ settings: CaptureSettings) -> CaptureRegion {
        CaptureRegion(
            left: 0,
            top: settings.normalizedTop * 100,
            right: 100,
            bottom: settings.normalizedBottom * 100,
            kind: .horizontal
        )
    }
}

private struct RecognizedLine {
    var text: String
    var box: CGRect
    var confidence: Float

    var isVertical: Bool {
        box.height > box.width * 1.3
    }
}

private struct RegionReading {
    var text: String
    var japaneseCount: Int
}

final class CaptionFrameProcessor {
    private let workQueue = DispatchQueue(label: "com.captionfloat.broadcast.ocr", qos: .userInitiated)
    private let ciContext = CIContext(options: [
        .workingColorSpace: NSNull(),
        .cacheIntermediates: false,
        .useSoftwareRenderer: false
    ])
    private let request: VNRecognizeTextRequest
    private var settings = CaptureSettings.default
    private var lastProcessTime: CFTimeInterval = 0
    private var lastForcedOCRTime: CFTimeInterval = 0
    private var lastFingerprints: [[UInt8]] = []
    private var ocrBusy = false
    private var consecutiveEmpty = 0
    private var outputBuffer: CVPixelBuffer?
    private var outputSize = CGSize.zero
    private let stateLock = NSLock()

    init() {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = [CaptionFloatConfig.visionRecognitionLanguage]
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.012
        // Accurate recognition is the neural-network path; it is the one that reads
        // Japanese (including vertical Japanese, supported by Live Text since iOS 17) reliably.
        request.recognitionLevel = .accurate
        if #available(iOS 16.0, *) {
            request.automaticallyDetectsLanguage = false
        }
        self.request = request
        reloadSettings()
    }

    func reloadSettings() {
        stateLock.lock()
        settings = CaptureSettings.loadForExtension()
        applyRecognitionLevelLocked()
        resetChangeDetectorLocked()
        stateLock.unlock()
    }

    /// Settings pushed from the main app over the loopback link.
    func applyRemoteSettings(_ remote: CaptureSettings) {
        stateLock.lock()
        settings = remote.clamped()
        applyRecognitionLevelLocked()
        resetChangeDetectorLocked()
        stateLock.unlock()
    }

    func resetChangeDetector() {
        stateLock.lock()
        resetChangeDetectorLocked()
        stateLock.unlock()
    }

    func shutdown() {
        workQueue.sync {
            self.outputBuffer = nil
            self.lastFingerprints = []
            self.ocrBusy = false
        }
    }

    private func applyRecognitionLevelLocked() {
        request.recognitionLevel = settings.ocrAccurate ? .accurate : .fast
        request.usesLanguageCorrection = settings.ocrAccurate
    }

    private func resetChangeDetectorLocked() {
        lastFingerprints = []
        lastForcedOCRTime = 0
        consecutiveEmpty = 0
    }

    func process(sampleBuffer: CMSampleBuffer, completion: @escaping (String) -> Void) {
        stateLock.lock()
        let now = CACurrentMediaTime()
        let interval = settings.ocrAccurate ? CaptionFloatConfig.accurateFrameInterval : CaptionFloatConfig.frameInterval
        if now - lastProcessTime < interval || ocrBusy {
            stateLock.unlock()
            return
        }
        lastProcessTime = now
        ocrBusy = true
        let currentSettings = settings
        stateLock.unlock()

        // Crop synchronously, before ReplayKit can recycle this sample buffer.
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            stateLock.lock()
            ocrBusy = false
            stateLock.unlock()
            return
        }
        let orientation = Self.orientation(from: sampleBuffer)
        let regions = Self.regions(for: currentSettings)
        var crops: [CVPixelBuffer?] = []
        var fingerprints: [[UInt8]] = []
        for region in regions {
            autoreleasepool {
                let cropped = crop(pixelBuffer, orientation: orientation, region: region)
                crops.append(cropped)
                fingerprints.append(cropped.map { PixelFingerprint.make(from: $0) } ?? [])
            }
        }
        let preparedCrops = crops
        let preparedFingerprints = fingerprints

        workQueue.async { [weak self] in
            guard let self else { return }
            autoreleasepool {
                self.handle(
                    crops: preparedCrops,
                    fingerprints: preparedFingerprints,
                    regions: regions,
                    now: now,
                    completion: completion
                )
            }
        }
    }

    private func handle(
        crops preparedCrops: [CVPixelBuffer?],
        fingerprints: [[UInt8]],
        regions: [CaptureRegion],
        now: CFTimeInterval,
        completion: @escaping (String) -> Void
    ) {
        defer {
            stateLock.lock()
            ocrBusy = false
            stateLock.unlock()
        }

        // Crops were rendered one at a time on the capture thread; OCR runs one crop at a time here.
        var crops = preparedCrops
        var readings: [RegionReading] = []

        stateLock.lock()
        var changed = fingerprints.count != lastFingerprints.count
        if !changed {
            for index in fingerprints.indices where PixelFingerprint.hasChanged(
                previous: lastFingerprints[index],
                current: fingerprints[index],
                threshold: CaptionFloatConfig.pixelDiffThreshold
            ) {
                changed = true
            }
        }
        let force = now - lastForcedOCRTime >= CaptionFloatConfig.forcedOCRInterval
        lastFingerprints = fingerprints
        stateLock.unlock()

        guard changed || force else {
            crops.removeAll()
            return
        }

        stateLock.lock()
        lastForcedOCRTime = now
        stateLock.unlock()

        for index in regions.indices {
            autoreleasepool {
                guard let cropped = crops[index] else {
                    readings.append(RegionReading(text: "", japaneseCount: 0))
                    return
                }
                readings.append(recognize(cropped, region: regions[index]))
                crops[index] = nil
            }
        }
        crops.removeAll()

        let chosen = Self.choose(readings, regions: regions)
        if chosen.isEmpty {
            stateLock.lock()
            consecutiveEmpty += 1
            let shouldClear = consecutiveEmpty >= 2
            stateLock.unlock()
            if shouldClear {
                completion("")
            }
        } else {
            stateLock.lock()
            consecutiveEmpty = 0
            stateLock.unlock()
            completion(chosen)
        }
    }

    private static func regions(for settings: CaptureSettings) -> [CaptureRegion] {
        switch settings.regionMode {
        case .auto:
            return [.rightVerticalStrip, .bottomBand]
        case .rightVertical:
            return [.rightVerticalStrip]
        case .bottomHorizontal:
            return [.bottomBand]
        case .custom:
            return [.customBand(settings)]
        }
    }

    /// Picks the region that contains Japanese text. When both do, the one with more Japanese characters wins
    /// (ties go to the right-side vertical strip, which is listed first).
    private static func choose(_ readings: [RegionReading], regions: [CaptureRegion]) -> String {
        var best: RegionReading?
        for reading in readings where reading.japaneseCount > 0 {
            if let current = best {
                if reading.japaneseCount > current.japaneseCount {
                    best = reading
                }
            } else {
                best = reading
            }
        }
        if let best { return best.text }
        // No Japanese characters anywhere: fall back to any non-empty reading (e.g. Latin names), else empty.
        return readings.first(where: { !$0.text.isEmpty })?.text ?? ""
    }

    private func recognize(_ pixelBuffer: CVPixelBuffer, region: CaptureRegion) -> RegionReading {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return RegionReading(text: "", japaneseCount: 0)
        }

        var lines: [RecognizedLine] = (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            guard candidate.confidence >= CaptionFloatConfig.ocrConfidenceFloor else { return nil }
            let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !Self.isNoise(trimmed) else { return nil }
            return RecognizedLine(text: trimmed, box: observation.boundingBox, confidence: candidate.confidence)
        }

        guard !lines.isEmpty else { return RegionReading(text: "", japaneseCount: 0) }

        let verticalCount = lines.filter(\.isVertical).count
        let treatAsVertical = region.kind == .rightVertical
            ? verticalCount > 0 || lines.count > 0 && lines.allSatisfy { $0.box.height >= $0.box.width }
            : verticalCount * 2 > lines.count

        if treatAsVertical {
            lines = Self.sortVertical(lines)
        } else {
            lines = Self.sortHorizontal(lines)
        }

        // Drop isolated single-character Latin/digit glitches, keep Japanese interjections (はい, えっ, うん).
        let japaneseTotal = lines.reduce(0) { $0 + Self.japaneseCharacterCount($1.text) }
        if japaneseTotal == 0 {
            lines = lines.filter { Self.japaneseCharacterCount($0.text) > 0 || $0.text.count >= 2 && $0.confidence >= 0.5 }
        }

        let text = Self.normalize(lines.map(\.text).joined(separator: "\n"))
        let count = Self.japaneseCharacterCount(text)
        return RegionReading(text: count > 0 ? text : (japaneseTotal == 0 && !text.isEmpty ? text : ""), japaneseCount: count)
    }

    /// Vertical Japanese: columns run right-to-left; characters inside a column run top-to-bottom.
    private static func sortVertical(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        // Group fragments that share the same column (similar horizontal centre).
        let sortedByX = lines.sorted { $0.box.midX > $1.box.midX }
        var columns: [[RecognizedLine]] = []
        for line in sortedByX {
            if var last = columns.last, let anchor = last.first {
                let tolerance = max(anchor.box.width, line.box.width) * 0.6
                if abs(anchor.box.midX - line.box.midX) <= tolerance {
                    last.append(line)
                    columns[columns.count - 1] = last
                    continue
                }
            }
            columns.append([line])
        }
        columns.sort { lhs, rhs in
            let lx = lhs.map(\.box.midX).reduce(0, +) / CGFloat(max(lhs.count, 1))
            let rx = rhs.map(\.box.midX).reduce(0, +) / CGFloat(max(rhs.count, 1))
            return lx > rx
        }
        return columns.flatMap { column in
            column.sorted { $0.box.midY > $1.box.midY }
        }
    }

    /// Horizontal subtitles: top-to-bottom, then left-to-right on the same line.
    private static func sortHorizontal(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        lines.sorted { lhs, rhs in
            if abs(lhs.box.midY - rhs.box.midY) > 0.04 {
                return lhs.box.midY > rhs.box.midY
            }
            return lhs.box.minX < rhs.box.minX
        }
    }

    static func japaneseCharacterCount(_ text: String) -> Int {
        var count = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x309F, // Hiragana
                 0x30A0...0x30FF, // Katakana
                 0x31F0...0x31FF, // Katakana phonetic extensions
                 0x3400...0x4DBF, // CJK Extension A
                 0x4E00...0x9FFF, // CJK Unified Ideographs
                 0xFF66...0xFF9D: // Half-width katakana
                count += 1
            default:
                break
            }
        }
        return count
    }

    /// Obvious non-caption noise: playback timestamps, lone symbols, lone Latin letters or digits.
    private static func isNoise(_ text: String) -> Bool {
        let compact = text.replacingOccurrences(of: " ", with: "")
        if compact.isEmpty { return true }
        if compact.range(of: "^[0-9]{1,2}(:[0-9]{2}){1,2}$", options: .regularExpression) != nil {
            return true
        }
        if japaneseCharacterCount(compact) > 0 { return false }
        if compact.count <= 1 { return true }
        let symbolsOnly = compact.unicodeScalars.allSatisfy { !CharacterSet.alphanumerics.contains($0) }
        return symbolsOnly
    }

    private func crop(_ pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, region: CaptureRegion) -> CVPixelBuffer? {
        var image = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        let extent = image.extent.integral
        guard extent.width > 8, extent.height > 8 else { return nil }

        image = image.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
        let width = extent.width
        let height = extent.height

        // Percentages are measured from the top-left of the visible screen.
        // After orientation is applied, Core Image origin is bottom-left.
        let minX = CGFloat(region.left / 100) * width
        let maxX = CGFloat(region.right / 100) * width
        let cropMinY = CGFloat(1.0 - region.bottom / 100) * height
        let cropMaxY = CGFloat(1.0 - region.top / 100) * height
        let cropRect = CGRect(x: minX, y: cropMinY, width: max(8, maxX - minX), height: max(8, cropMaxY - cropMinY))
            .integral
            .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard cropRect.width >= 8, cropRect.height >= 8 else { return nil }

        let cropped = image.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))

        let maxDimension = CaptionFloatConfig.maxCropDimension
        let scale = min(1, maxDimension / max(cropRect.width, cropRect.height, 1))
        let targetSize = CGSize(
            width: max(8, (cropRect.width * scale).rounded()),
            height: max(8, (cropRect.height * scale).rounded())
        )

        guard let buffer = recycledBuffer(size: targetSize) else { return nil }
        let scaled = scale < 1 ? cropped.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : cropped
        ciContext.render(
            scaled,
            to: buffer,
            bounds: CGRect(origin: .zero, size: targetSize),
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return buffer
    }

    private func recycledBuffer(size: CGSize) -> CVPixelBuffer? {
        if let outputBuffer, outputSize == size {
            return outputBuffer
        }
        var buffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(size.width),
            Int(size.height),
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else { return nil }
        outputBuffer = buffer
        outputSize = size
        return buffer
    }

    private static func orientation(from sampleBuffer: CMSampleBuffer) -> CGImagePropertyOrientation {
        if let number = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
           let orientation = CGImagePropertyOrientation(rawValue: number.uint32Value) {
            return orientation
        }
        return .up
    }

    static func normalize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{3000}", with: " ")
            .replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\n{2,}", with: "\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
