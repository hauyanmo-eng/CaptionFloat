import SwiftUI

struct OverlayStylePreview: View {
    @EnvironmentObject private var settings: OverlaySettings
    let japanese: String
    let chinese: String

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            if settings.showOriginalJapanese, !japanese.isEmpty {
                Text(CaptionLineCleaner.collapseDuplicateLines(japanese))
                    .font(.system(size: CGFloat(max(12, settings.fontSize * 0.72)), weight: .medium))
                    .foregroundStyle(settings.textColor.opacity(0.82))
                    .multilineTextAlignment(.center)
            }
            Text(chinese.isEmpty ? chinese : CaptionLineCleaner.collapseDuplicateLines(chinese))
                .font(.system(size: CGFloat(settings.fontSize), weight: .semibold))
                .foregroundStyle(settings.textColor)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .bottom)
        .background(settings.backgroundColor.opacity(settings.backgroundOpacity), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct SettingsView: View {
    @EnvironmentObject private var settings: OverlaySettings
    @EnvironmentObject private var pip: PictureInPictureSession

    var body: some View {
        Form {
            Section("Floating window text") {
                VStack(alignment: .leading) {
                    Text("Font size: \(Int(settings.fontSize)) pt")
                    Slider(value: $settings.fontSize, in: 14.0...38.0, step: 1.0)
                }
                ColorPicker("Text colour", selection: $settings.textColor, supportsOpacity: false)
                ColorPicker("Background colour", selection: $settings.backgroundColor, supportsOpacity: false)
                VStack(alignment: .leading) {
                    Text("Background opacity: \(Int(settings.backgroundOpacity * 100))%")
                    Slider(value: $settings.backgroundOpacity, in: 0.15...1.0)
                }
                Toggle("Show original Japanese above Traditional Chinese", isOn: $settings.showOriginalJapanese)
            }

            Section("Subtitle position") {
                Picker("Subtitle position", selection: $settings.regionMode) {
                    ForEach(CaptureRegionMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Text(settings.regionMode.explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                CaptureBandPreview(
                    topPercent: settings.bandTopPercent,
                    bottomPercent: settings.bandBottomPercent,
                    mode: settings.regionMode
                )
            }

            Section("Custom capture band") {
                Text("Used only when Subtitle position is Custom. Percentages are measured from the top of the screen.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading) {
                    Text("Band top: \(Int(settings.bandTopPercent))%")
                    Slider(value: $settings.bandTopPercent, in: 0.0...92.0, step: 1.0)
                }
                VStack(alignment: .leading) {
                    Text("Band bottom: \(Int(settings.bandBottomPercent))%")
                    Slider(value: $settings.bandBottomPercent, in: 8.0...100.0, step: 1.0)
                }
                Toggle("More accurate OCR (recommended for Japanese)", isOn: $settings.ocrAccurate)
            }

            Section("Preview") {
                OverlayStylePreview(
                    japanese: "日本語の字幕",
                    chinese: "繁體中文字幕預覽"
                )
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }
        }
        .navigationTitle("Settings")
        .onChange(of: settings.fontSize) { _, _ in pip.apply(settings: settings) }
        .onChange(of: settings.backgroundOpacity) { _, _ in pip.apply(settings: settings) }
        .onChange(of: settings.showOriginalJapanese) { _, _ in pip.apply(settings: settings) }
        .onChange(of: settings.textColor) { _, _ in pip.apply(settings: settings) }
        .onChange(of: settings.backgroundColor) { _, _ in pip.apply(settings: settings) }
        .onChange(of: settings.bandTopPercent) { _, _ in settings.clampBandIfNeeded() }
        .onChange(of: settings.bandBottomPercent) { _, _ in settings.clampBandIfNeeded() }
    }
}
