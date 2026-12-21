import CoreVideo
import Foundation

enum PixelFingerprint {
    static func make(from pixelBuffer: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return [] }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard width > 0, height > 0 else { return [] }

        let sampleWidth = 48
        let sampleHeight = 16
        var values = [UInt8](repeating: 0, count: sampleWidth * sampleHeight)
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        for y in 0..<sampleHeight {
            let srcY = min(height - 1, y * height / sampleHeight)
            for x in 0..<sampleWidth {
                let srcX = min(width - 1, x * width / sampleWidth)
                let offset = srcY * bytesPerRow + srcX * 4
                let b = Int(ptr[offset])
                let g = Int(ptr[offset + 1])
                let r = Int(ptr[offset + 2])
                values[y * sampleWidth + x] = UInt8((r * 3 + g * 4 + b) / 8)
            }
        }
        return values
    }

    static func hasChanged(previous: [UInt8], current: [UInt8], threshold: Double) -> Bool {
        guard !current.isEmpty else { return false }
        guard previous.count == current.count else { return true }
        var total = 0
        for index in 0..<current.count {
            total += abs(Int(current[index]) - Int(previous[index]))
        }
        let mean = Double(total) / Double(current.count)
        return mean >= threshold
    }
}
