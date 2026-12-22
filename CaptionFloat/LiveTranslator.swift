import Combine
import Foundation
import Translation

@MainActor
final class LiveTranslator: ObservableObject {
    @Published var configuration: TranslationSession.Configuration?
    @Published var languageStatusText = "Checking Japanese → Traditional Chinese language packs…"
    @Published var needsLanguageDownload = false
    @Published var lastError: String?
    @Published var isReady = false

    private var cache = LRUCache<String, String>(capacity: 80)
    private var continuation: AsyncStream<String>.Continuation?
    private var stream: AsyncStream<String>?
    private var latestRequested = ""
    private var generation = 0

    var onTranslation: ((String, String) -> Void)?

    func start() {
        if stream == nil {
            var captured: AsyncStream<String>.Continuation?
            stream = AsyncStream<String>(bufferingPolicy: .bufferingNewest(1)) { continuation in
                captured = continuation
            }
            continuation = captured
        }
        if configuration == nil {
            configuration = TranslationSession.Configuration(
                source: Locale.Language(identifier: CaptionFloatConfig.sourceLanguageIdentifier),
                target: Locale.Language(identifier: CaptionFloatConfig.targetLanguageIdentifier)
            )
        }
    }

    func prepareDownloads() {
        start()
        configuration?.invalidate()
    }

    func translate(_ japanese: String) {
        latestRequested = japanese
        generation += 1
        if japanese.isEmpty {
            onTranslation?("", "")
            return
        }
        if let cached = cache.value(for: japanese) {
            onTranslation?(japanese, CaptionLineCleaner.collapseDuplicateLines(cached))
            return
        }
        continuation?.yield(japanese)
    }

    func serve(session: TranslationSession) async {
        start()
        await refreshAvailability()
        do {
            try await session.prepareTranslation()
            needsLanguageDownload = false
            lastError = nil
            isReady = true
            languageStatusText = "On-device Japanese → Traditional Chinese translation is ready."
        } catch {
            lastError = error.localizedDescription
            languageStatusText = "iOS asked to download language packs, or translation is not ready yet. Follow the prompt, or install Japanese and Traditional Chinese in the Translate app."
            needsLanguageDownload = true
        }

        guard let stream else { return }
        for await japanese in stream {
            let currentGeneration = generation
            if japanese.isEmpty { continue }
            if japanese != latestRequested { continue }
            if let cached = cache.value(for: japanese) {
                onTranslation?(japanese, CaptionLineCleaner.collapseDuplicateLines(cached))
                continue
            }
            do {
                let response = try await session.translate(japanese)
                // Translation keeps the OCR line order; it does not reverse columns.
                // Collapse any repeated line the model echoes back.
                let translated = CaptionLineCleaner.collapseDuplicateLines(
                    response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                cache.insert(translated, for: japanese)
                if currentGeneration == generation, japanese == latestRequested {
                    lastError = nil
                    isReady = true
                    needsLanguageDownload = false
                    onTranslation?(japanese, translated)
                }
            } catch {
                lastError = error.localizedDescription
                if currentGeneration == generation {
                    onTranslation?(japanese, "（翻譯暫時無法使用）")
                }
            }
        }
    }

    func refreshAvailability() async {
        let availability = LanguageAvailability()
        let source = Locale.Language(identifier: CaptionFloatConfig.sourceLanguageIdentifier)
        let target = Locale.Language(identifier: CaptionFloatConfig.targetLanguageIdentifier)
        let status = await availability.status(from: source, to: target)
        switch status {
        case .installed:
            needsLanguageDownload = false
            isReady = true
            languageStatusText = "Japanese and Traditional Chinese language packs are installed. Translation stays on this iPad and does not need the internet."
        case .supported:
            needsLanguageDownload = true
            isReady = false
            languageStatusText = "Japanese → Traditional Chinese is supported, but the offline language packs still need to be downloaded. Tap Prepare Language Packs and accept the iOS prompt."
        case .unsupported:
            needsLanguageDownload = false
            isReady = false
            languageStatusText = "This iPad reports that Japanese → Traditional Chinese translation is unavailable."
        @unknown default:
            languageStatusText = "Could not determine language-pack status."
        }
    }
}
