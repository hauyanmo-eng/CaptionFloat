import CoreMedia
import CoreVideo
import UIKit

enum SubtitleFrameRenderer {
    static func render(
        japanese: String,
        chinese: String,
        settings: OverlaySettingsSnapshot,
        size: CGSize
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let rect = CGRect(origin: .zero, size: size)
            UIColor.clear.setFill()
            context.fill(rect)

            let inset = rect.insetBy(dx: 18, dy: 16)
            let path = UIBezierPath(roundedRect: inset, cornerRadius: 22)
            settings.backgroundColor.setFill()
            path.fill()

            var lines: [NSAttributedString] = []
            let japaneseText = CaptionLineCleaner.collapseDuplicateLines(japanese)
            if settings.showOriginalJapanese, !japaneseText.isEmpty {
                lines.append(attributed(japaneseText, fontSize: max(12, settings.fontSize * 0.72), color: settings.textColor.withAlphaComponent(0.82), weight: .medium))
            }
            let chineseText = chinese.isEmpty ? "等待字幕…" : CaptionLineCleaner.collapseDuplicateLines(chinese)
            lines.append(attributed(chineseText, fontSize: settings.fontSize, color: settings.textColor, weight: .semibold))

            let combined = NSMutableAttributedString()
            for (index, line) in lines.enumerated() {
                if index > 0 {
                    combined.append(NSAttributedString(string: "\n"))
                }
                combined.append(line)
            }

            // Draw from the bottom so the newest line stays at the bottom and older lines move up.
            // The first line of the string is still the top of the caption, so a two-line sentence
            // reads top to bottom.
            let textRect = inset.insetBy(dx: 18, dy: 12)
            let bounds = combined.boundingRect(
                with: CGSize(width: textRect.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
            let textHeight = ceil(bounds.height)
            let drawRect = CGRect(
                x: textRect.minX,
                y: textRect.maxY - textHeight,
                width: textRect.width,
                height: max(textHeight, 1)
            )
            context.cgContext.saveGState()
            context.cgContext.clip(to: textRect)
            combined.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            context.cgContext.restoreGState()
        }
    }

    static func makeSampleBuffer(from image: UIImage, presentationTime: CMTime) -> CMSampleBuffer? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height

        var pixelBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &format)
        guard let format else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard let sampleBuffer else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return sampleBuffer
    }

    private static func attributed(_ text: String, fontSize: Double, color: UIColor, weight: UIFont.Weight) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        return NSAttributedString(
            string: text,
            attributes: [
                .font: UIFont.systemFont(ofSize: CGFloat(fontSize), weight: weight),
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]
        )
    }
}

struct OverlaySettingsSnapshot {
    var fontSize: Double
    var backgroundColor: UIColor
    var textColor: UIColor
    var showOriginalJapanese: Bool
}
