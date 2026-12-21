import Combine
import SwiftUI
import UIKit

@MainActor
final class OverlaySettings: ObservableObject {
    @Published var fontSize: Double {
        didSet { persist() }
    }
    @Published var backgroundColor: Color {
        didSet { persist() }
    }
    @Published var backgroundOpacity: Double {
        didSet { persist() }
    }
    @Published var textColor: Color {
        didSet { persist() }
    }
    @Published var showOriginalJapanese: Bool {
        didSet { persist() }
    }
    @Published var bandTopPercent: Double {
        didSet { persistCapture() }
    }
    @Published var bandBottomPercent: Double {
        didSet { persistCapture() }
    }
    @Published var ocrAccurate: Bool {
        didSet { persistCapture() }
    }
    @Published var regionMode: CaptureRegionMode {
        didSet { persistCapture() }
    }

    private var isLoading = true

    init() {
        let defaults = AppGroupResolver.sharedDefaults()
        fontSize = defaults.object(forKey: SharedDefaultsKey.fontSize) as? Double ?? 24
        backgroundOpacity = defaults.object(forKey: SharedDefaultsKey.backgroundOpacity) as? Double ?? 0.62
        showOriginalJapanese = defaults.object(forKey: SharedDefaultsKey.showOriginalJapanese) as? Bool ?? false
        // Accurate OCR is the default from v2 on (fast OCR is unreliable for Japanese).
        _ = CaptureSettings.load()
        ocrAccurate = defaults.object(forKey: SharedDefaultsKey.ocrAccurate) as? Bool ?? true

        let bg = Self.color(
            defaults: defaults,
            r: SharedDefaultsKey.backgroundRed,
            g: SharedDefaultsKey.backgroundGreen,
            b: SharedDefaultsKey.backgroundBlue,
            fallback: UIColor.black
        )
        backgroundColor = Color(uiColor: bg)

        let fg = Self.color(
            defaults: defaults,
            r: SharedDefaultsKey.textRed,
            g: SharedDefaultsKey.textGreen,
            b: SharedDefaultsKey.textBlue,
            fallback: UIColor.white
        )
        textColor = Color(uiColor: fg)

        let capture = CaptureSettings.load()
        bandTopPercent = capture.bandTopPercent
        bandBottomPercent = capture.bandBottomPercent
        regionMode = capture.regionMode
        ocrAccurate = capture.ocrAccurate
        isLoading = false
    }

    var uiBackgroundColor: UIColor {
        UIColor(backgroundColor).withAlphaComponent(CGFloat(backgroundOpacity))
    }

    var uiTextColor: UIColor {
        UIColor(textColor)
    }

    var captureSettings: CaptureSettings {
        CaptureSettings(
            bandTopPercent: bandTopPercent,
            bandBottomPercent: bandBottomPercent,
            ocrAccurate: ocrAccurate,
            regionMode: regionMode
        ).clamped()
    }

    func clampBandIfNeeded() {
        let clamped = CaptureSettings(
            bandTopPercent: bandTopPercent,
            bandBottomPercent: bandBottomPercent,
            ocrAccurate: ocrAccurate,
            regionMode: regionMode
        ).clamped()
        if clamped.bandTopPercent != bandTopPercent {
            bandTopPercent = clamped.bandTopPercent
        }
        if clamped.bandBottomPercent != bandBottomPercent {
            bandBottomPercent = clamped.bandBottomPercent
        }
    }

    private func persist() {
        guard !isLoading else { return }
        let defaults = AppGroupResolver.sharedDefaults()
        defaults.set(fontSize, forKey: SharedDefaultsKey.fontSize)
        defaults.set(backgroundOpacity, forKey: SharedDefaultsKey.backgroundOpacity)
        defaults.set(showOriginalJapanese, forKey: SharedDefaultsKey.showOriginalJapanese)
        Self.store(UIColor(backgroundColor), defaults: defaults, r: SharedDefaultsKey.backgroundRed, g: SharedDefaultsKey.backgroundGreen, b: SharedDefaultsKey.backgroundBlue)
        Self.store(UIColor(textColor), defaults: defaults, r: SharedDefaultsKey.textRed, g: SharedDefaultsKey.textGreen, b: SharedDefaultsKey.textBlue)
        defaults.synchronize()
        NotificationCenter.default.post(name: .overlayStyleDidChange, object: nil)
    }

    private func persistCapture() {
        guard !isLoading else { return }
        clampBandIfNeeded()
        CaptureSettings(
            bandTopPercent: bandTopPercent,
            bandBottomPercent: bandBottomPercent,
            ocrAccurate: ocrAccurate,
            regionMode: regionMode
        ).save()
    }

    private static func color(defaults: UserDefaults, r: String, g: String, b: String, fallback: UIColor) -> UIColor {
        guard defaults.object(forKey: r) != nil else { return fallback }
        return UIColor(
            red: CGFloat(defaults.double(forKey: r)),
            green: CGFloat(defaults.double(forKey: g)),
            blue: CGFloat(defaults.double(forKey: b)),
            alpha: 1
        )
    }

    private static func store(_ color: UIColor, defaults: UserDefaults, r: String, g: String, b: String) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        defaults.set(Double(red), forKey: r)
        defaults.set(Double(green), forKey: g)
        defaults.set(Double(blue), forKey: b)
    }
}

extension Notification.Name {
    static let overlayStyleDidChange = Notification.Name("captionfloat.overlayStyleDidChange")
}
