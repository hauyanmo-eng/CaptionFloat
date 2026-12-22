import Foundation

/// Shared caption-line cleanup used by OCR output, translation, and the overlay.
/// Keeps the first copy of a repeated line so reading order stays top to bottom.
enum CaptionLineCleaner {
    static func collapseDuplicateLines(_ text: String) -> String {
        let rawLines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var kept: [String] = []
        var seen = Set<String>()

        for line in rawLines {
            let key = canonical(line)
            guard !key.isEmpty else { continue }

            if seen.contains(key) {
                continue
            }

            if let last = kept.last {
                let lastKey = canonical(last)
                if lastKey == key || lastKey.hasPrefix(key) || lastKey.hasSuffix(key) {
                    continue
                }
                if key.hasPrefix(lastKey) || key.hasSuffix(lastKey) {
                    seen.remove(lastKey)
                    kept.removeLast()
                }
            }

            seen.insert(key)
            kept.append(line)
        }

        return kept.joined(separator: "\n")
    }

    static func canonical(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{3000}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Joins OCR fragments that belong to the same column or row, dropping overlap.
    static func mergeFragments(_ parts: [String]) -> String {
        var result = ""
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if result.isEmpty {
                result = trimmed
                continue
            }
            if result.contains(trimmed) {
                continue
            }
            if trimmed.contains(result) {
                result = trimmed
                continue
            }

            let maxOverlap = min(result.count, trimmed.count)
            var merged = false
            if maxOverlap > 0 {
                for length in stride(from: maxOverlap, through: 1, by: -1) {
                    if result.suffix(length) == trimmed.prefix(length) {
                        result += trimmed.dropFirst(length)
                        merged = true
                        break
                    }
                }
            }
            if !merged {
                result += trimmed
            }
        }
        return result
    }
}
