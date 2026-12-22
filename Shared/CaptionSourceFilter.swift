import Foundation

/// Separates real Japanese captions from text the capture region can pick up
/// by accident: the floating window's own Traditional Chinese, and Netflix controls.
enum CaptionSourceFilter {
    static func kanaCount(_ text: String) -> Int {
        var count = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x309F, // Hiragana
                 0x30A0...0x30FF, // Katakana
                 0x31F0...0x31FF, // Katakana phonetic extensions
                 0xFF66...0xFF9D: // Half-width katakana
                count += 1
            default:
                break
            }
        }
        return count
    }

    static func kanjiCount(_ text: String) -> Int {
        var count = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF:
                count += 1
            default:
                break
            }
        }
        return count
    }

    /// Netflix player chrome, including Traditional Chinese UI on a Chinese iPad.
    static func isPlayerChrome(_ text: String) -> Bool {
        let compact = CaptionLineCleaner.canonical(text)
        if compact.isEmpty { return true }

        let phrases = [
            "音訊和字幕", "音讯和字幕", "音声と字幕", "オーディオと字幕",
            "下一集", "上一集", "次のエピソード", "前のエピソード",
            "跳過片頭", "跳過前情", "スキップ",
            "AudioSubtitles", "Audio&Subtitles", "NextEpisode", "Subtitles"
        ]
        if phrases.contains(where: { compact.localizedCaseInsensitiveContains($0) }) {
            return true
        }

        // Garbled OCR of the control bar, such as "WE 數E音訊和字▶下一集".
        if compact.contains("音訊") || compact.contains("音讯") || compact.contains("下一集") {
            return true
        }
        return false
    }

    /// Traditional Chinese overlay text has kanji but no kana. Japanese dialogue almost always has kana.
    static func isOverlayFeedback(_ text: String) -> Bool {
        if isPlayerChrome(text) { return true }
        if kanaCount(text) > 0 { return false }
        if containsChineseMarker(text) { return true }
        // Longer kanji-only lines are the floating window's Chinese, not Japanese CC.
        // Short kanji-only Japanese such as 了解 or a character name is kept.
        return kanjiCount(text) >= 5
    }

    static func shouldKeepSourceLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if isPlayerChrome(trimmed) || isOverlayFeedback(trimmed) { return false }
        if kanaCount(trimmed) > 0 { return true }
        // Kanji-only Japanese titles and names are kept when they do not look like Chinese UI.
        return kanjiCount(trimmed) > 0
    }

    static func keepSourceLines(_ text: String) -> String {
        let kept = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { shouldKeepSourceLine($0) }
        return CaptionLineCleaner.collapseDuplicateLines(kept.joined(separator: "\n"))
    }

    private static func containsChineseMarker(_ text: String) -> Bool {
        let markers = [
            "這", "麼", "嗎", "們", "個", "沒", "說", "對", "會", "來", "國",
            "學", "體", "點", "與", "裡", "讓", "從", "應", "當", "經", "還",
            "請", "謝", "覺", "為", "喔", "什麼", "沒有", "我們", "你們", "他們",
            "這個", "那個", "已經", "現在", "不是", "這樣", "怎麼", "為什麼"
        ]
        return markers.contains { text.contains($0) }
    }
}
