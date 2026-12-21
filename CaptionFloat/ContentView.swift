import SwiftUI
import Translation

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: OverlaySettings
    @EnvironmentObject private var translator: LiveTranslator
    @EnvironmentObject private var pip: PictureInPictureSession

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    languageCard
                    liveCaptionCard
                    controlsCard
                    previewCard
                    statusCard
                    instructionsCard
                }
                .padding(20)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("CaptionFloat")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Settings") {
                        SettingsView()
                    }
                }
            }
        }
        .translationTask(translator.configuration) { session in
            await translator.serve(session: session)
        }
        .task {
            await translator.refreshAvailability()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Japanese Netflix captions → Traditional Chinese")
                .font(.title2.weight(.semibold))
            Text("On-device OCR and Apple Translation. No API keys, no Mac required after you install the app.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var languageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Offline language packs", systemImage: "character.book.closed")
                .font(.headline)
            Text(translator.languageStatusText)
                .font(.subheadline)
            if translator.needsLanguageDownload {
                VStack(alignment: .leading, spacing: 6) {
                    Text("If iOS does not show a download prompt:")
                        .font(.footnote.weight(.semibold))
                    Text("1. Open the Translate app.\n2. Tap the download / languages button.\n3. Download Japanese and Chinese (Traditional).\n4. Return here and tap Prepare Language Packs.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("You can also use Settings → Apps → Translate → Downloaded Languages.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if let error = translator.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button("Prepare Language Packs") {
                translator.prepareDownloads()
            }
            .buttonStyle(.borderedProminent)
        }
        .cardStyle()
    }

    private var liveCaptionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Live captions", systemImage: "captions.bubble")
                .font(.headline)
            captionBlock(title: "Japanese OCR", text: model.japaneseCaption.isEmpty ? "—" : model.japaneseCaption)
            captionBlock(title: "Traditional Chinese", text: model.chineseCaption.isEmpty ? "—" : model.chineseCaption)
        }
        .cardStyle()
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Start translating Netflix", systemImage: "play.rectangle.on.rectangle")
                .font(.headline)

            HStack(alignment: .center, spacing: 16) {
                BroadcastPickerView()
                    .frame(width: 68, height: 68)
                    .background(Color.red.opacity(0.9), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("1. Start screen capture")
                        .font(.subheadline.weight(.semibold))
                    Text("Tap the red button, choose CaptionFloat Capture, then Start Broadcast. Leave the microphone off.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                Button(pip.isActive ? "Floating Window On" : "2. Start Floating Window") {
                    model.startFloatingWindow()
                }
                .buttonStyle(.borderedProminent)
                .disabled(pip.isActive)

                Button("Stop Floating Window") {
                    model.stopFloatingWindow()
                }
                .buttonStyle(.bordered)
                .disabled(!pip.isActive)
            }

            Text("3. Switch to Netflix, play a Japanese title, and turn on Japanese closed captions. Drag or pinch the floating window to move and resize it.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let error = pip.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .cardStyle()
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Floating window preview", systemImage: "pip")
                .font(.headline)
            OverlayStylePreview(
                japanese: model.japaneseCaption,
                chinese: model.chineseCaption.isEmpty ? "啟動浮動字幕後，這裡會顯示繁體中文翻譯。" : model.chineseCaption
            )
            Text("The same styled frames are shown in the movable Picture in Picture window over Netflix.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Status", systemImage: "info.circle")
                .font(.headline)
            statusRow("Screen capture", model.broadcastActive ? "Running" : "Stopped")
            statusRow("Floating window", pip.isActive ? "Visible" : "Hidden")
            statusRow("Shared App Group", model.sharedContainerReady ? model.resolvedAppGroup : "Unavailable — reinstall and keep app extensions")
            statusRow("Translation", translator.isReady ? "Ready" : "Waiting for language packs")
        }
        .cardStyle()
    }

    private var instructionsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("If captions are missed", systemImage: "slider.horizontal.3")
                .font(.headline)
            Text("Open Settings and move the capture band so the yellow area covers Netflix’s Japanese subtitles. The default is the bottom 25% of the screen.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private func captionBlock(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func statusRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

private extension View {
    func cardStyle() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
