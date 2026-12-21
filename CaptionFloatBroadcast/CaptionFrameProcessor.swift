import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import QuartzCore
import ReplayKit
import Vision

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
    private var lastFingerprint: [UInt8] = []
    private var ocrBusy = false
    private var consecutiveEmpty = 0
    private var outputBuffer: CVPixelBuffer?
    private var outputSize = CGSize.zero
    private let stateLock = NSLock()

    init() {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = [CaptionFloatConfig.visionRecognitionLanguage]
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.018
        request.recognitionLevel = .fast
        if #available(iOS 16.0, *) {
            request.automaticallyDetectsLanguage = false
        }
        self.request = request
        reloadSettings()
    }

    func reloadSettings() {
        stateLock.lock()
        settings = CaptureSettings.load()
        request.recognitionLevel = settings.ocrAccurate ? .accurate : .fast
        request.usesLanguageCorrection = settings.ocrAccurate
        lastFingerprint = []
        lastForcedOCRTime = 0
        consecutiveEmpty = 0
        stateLock.unlock()
    }

    func resetChangeDetector() {
        stateLock.lock()
        lastFingerprint = []
        lastForcedOCRTime = 0
        consecutiveEmpty = 0
        stateLock.unlock()
    }

    func shutdown() {
        workQueue.sync {
            self.outputBuffer = nil
            self.lastFingerprint = []
            self.ocrBusy = false
        }
    }

    func process(sampleBuffer: CMSampleBuffer, completion: @escaping (String) -> Void) {
        stateLock.lock()
        let now = CACurrentMediaTime()
        if now - lastProcessTime < CaptionFloatConfig.frameInterval || ocrBusy {
            stateLock.unlock()
            return
        }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            stateLock.unlock()
            return
        }
        lastProcessTime = now
        ocrBusy = true
        let currentSettings = settings
        stateLock.unlock()

        let orientation = Self.orientation(from: sampleBuffer)
        guard let cropped = cropSubtitleBand(from: pixelBuffer, orientation: orientation, settings: currentSettings) else {
            stateLock.lock()
            ocrBusy = false
            stateLock.unlock()
            return
        }

        workQueue.async { [weak self] in
            guard let self else { return }
            autoreleasepool {
                self.handleCroppedBand(cropped, now: now, completion: completion)
            }
        }
    }

    private func handleCroppedBand(_ cropped: CVPixelBuffer, now: CFTimeInterval, completion: @escaping (String) -> Void) {
        defer {
            stateLock.lock()
            ocrBusy = false
            stateLock.unlock()
        }

        let fingerprint = PixelFingerprint.make(from: cropped)
        stateLock.lock()
        let changed = PixelFingerprint.hasChanged(previous: lastFingerprint, current: fingerprint, threshold: CaptionFloatConfig.pixelDiffThreshold)
        let force = now - lastForcedOCRTime >= CaptionFloatConfig.forcedOCRInterval
        lastFingerprint = fingerprint
        stateLock.unlock()

        guard changed || force else { return }

        stateLock.lock()
        lastForcedOCRTime = now
        stateLock.unlock()

        let text = recognize(cropped)
        if text.isEmpty {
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
            completion(text)
        }
    }

    private func recognize(_ pixelBuffer: CVPixelBuffer) -> String {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return ""
        }

        let observations = (request.results ?? []).compactMap { observation -> (String, CGRect, Float)? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            guard candidate.confidence >= CaptionFloatConfig.ocrConfidenceFloor else { return nil }
            let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return (trimmed, observation.boundingBox, candidate.confidence)
        }

        let sorted = observations.sorted { lhs, rhs in
            if abs(lhs.1.midY - rhs.1.midY) > 0.04 {
                return lhs.1.midY > rhs.1.midY
            }
            return lhs.1.minX < rhs.1.minX
        }

        return Self.normalize(sorted.map(\.0).joined(separator: "\n"))
    }

    private func cropSubtitleBand(from pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, settings: CaptureSettings) -> CVPixelBuffer? {
        var image = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        let extent = image.extent.integral
        guard extent.width > 8, extent.height > 8 else { return nil }

        image = image.transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
        let width = extent.width
        let height = extent.height

        // Settings are stored as percentages from the top of the visible screen.
        // After orientation is applied, Core Image origin is bottom-left.
        let topFromTop = settings.normalizedTop
        let bottomFromTop = settings.normalizedBottom
        let cropMinY = (1.0 - bottomFromTop) * height
        let cropMaxY = (1.0 - topFromTop) * height
        let cropHeight = max(8, cropMaxY - cropMinY)
        let cropRect = CGRect(x: 0, y: cropMinY, width: width, height: cropHeight).integral

        let cropped = image.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))

        let maxWidth: CGFloat = 960
        let scale = min(1, maxWidth / max(cropRect.width, 1))
        let targetSize = CGSize(
            width: max(8, (cropRect.width * scale).rounded()),
            height: max(8, (cropRect.height * scale).rounded())
        )

        guard let buffer = recycledBuffer(size: targetSize) else { return nil }
        let scaled = cropped.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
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
