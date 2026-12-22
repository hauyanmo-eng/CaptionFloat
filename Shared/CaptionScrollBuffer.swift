import Foundation

/// Rolling caption window. New lines enter at the bottom; older lines move up.
struct CaptionScrollBuffer {
    var maxLines = 6
    private(set) var japaneseLines: [String] = []
    private(set) var chineseLines: [String] = []

    var japaneseText: String { japaneseLines.joined(separator: "\n") }
    var chineseText: String { chineseLines.joined(separator: "\n") }
    var isEmpty: Bool { japaneseLines.isEmpty && chineseLines.isEmpty }

    mutating func reset() {
        japaneseLines.removeAll(keepingCapacity: true)
        chineseLines.removeAll(keepingCapacity: true)
    }

    mutating func ingest(japanese: String, chinese: String) {
        let source = CaptionSourceFilter.keepSourceLines(japanese)
        let translated = CaptionLineCleaner.collapseDuplicateLines(chinese)
        guard !source.isEmpty, !translated.isEmpty else { return }

        merge(lines: split(source), into: &japaneseLines)
        merge(lines: split(translated), into: &chineseLines)
        trim(&japaneseLines)
        trim(&chineseLines)
    }

    private func merge(lines: [String], into history: inout [String]) {
        guard !lines.isEmpty else { return }

        if lines.count == 1, let last = history.last, isRefinement(previous: last, next: lines[0]) {
            history[history.count - 1] = lines[0]
            return
        }

        let historyKeys = Set(history.map(CaptionLineCleaner.canonical))
        let incomingKeys = lines.map(CaptionLineCleaner.canonical)
        if incomingKeys.allSatisfy({ historyKeys.contains($0) }) {
            return
        }

        for line in lines {
            let key = CaptionLineCleaner.canonical(line)
            if historyKeys.contains(key) { continue }
            if let last = history.last, isRefinement(previous: last, next: line) {
                history[history.count - 1] = line
                continue
            }
            history.append(line)
        }
    }

    private func isRefinement(previous: String, next: String) -> Bool {
        let old = CaptionLineCleaner.canonical(previous)
        let new = CaptionLineCleaner.canonical(next)
        guard !old.isEmpty, !new.isEmpty else { return false }
        if old == new { return true }
        return new.hasPrefix(old) || old.hasPrefix(new)
    }

    private func trim(_ lines: inout [String]) {
        if lines.count > maxLines {
            lines.removeFirst(lines.count - maxLines)
        }
    }

    private func split(_ text: String) -> [String] {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
