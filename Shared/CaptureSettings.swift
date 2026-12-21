import Foundation

/// Where on the screen the Japanese subtitles are drawn.
enum CaptureRegionMode: String, Codable, CaseIterable, Identifiable {
    /// Scan both the right-side vertical strip and the bottom band, and keep whichever has Japanese text.
    case auto
    /// Vertical Japanese text on the right side (typical Netflix Japanese CC).
    case rightVertical
    /// Horizontal subtitles along the bottom.
    case bottomHorizontal
    /// The user's custom horizontal band (Band top / Band bottom sliders).
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .rightVertical: return "Right vertical"
        case .bottomHorizontal: return "Bottom"
        case .custom: return "Custom"
        }
    }

    var explanation: String {
        switch self {
        case .auto:
            return "Checks the right side (vertical Japanese) and the bottom of the screen, and uses whichever shows Japanese text."
        case .rightVertical:
            return "Reads the vertical Japanese captions on the right side of the screen, like Netflix Japanese CC."
        case .bottomHorizontal:
            return "Reads horizontal subtitles in the bottom 26% of the screen."
        case .custom:
            return "Reads only the horizontal band set by the Band top and Band bottom sliders."
        }
    }
}

struct CaptureSettings: Codable, Equatable {
    var bandTopPercent: Double
    var bandBottomPercent: Double
    var ocrAccurate: Bool
    var regionMode: CaptureRegionMode

    static let `default` = CaptureSettings(
        bandTopPercent: CaptionFloatConfig.defaultBandTopPercent,
        bandBottomPercent: CaptionFloatConfig.defaultBandBottomPercent,
        ocrAccurate: true,
        regionMode: .auto
    )

    init(
        bandTopPercent: Double,
        bandBottomPercent: Double,
        ocrAccurate: Bool,
        regionMode: CaptureRegionMode = .auto
    ) {
        self.bandTopPercent = bandTopPercent
        self.bandBottomPercent = bandBottomPercent
        self.ocrAccurate = ocrAccurate
        self.regionMode = regionMode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bandTopPercent = try container.decodeIfPresent(Double.self, forKey: .bandTopPercent) ?? CaptionFloatConfig.defaultBandTopPercent
        bandBottomPercent = try container.decodeIfPresent(Double.self, forKey: .bandBottomPercent) ?? CaptionFloatConfig.defaultBandBottomPercent
        ocrAccurate = try container.decodeIfPresent(Bool.self, forKey: .ocrAccurate) ?? true
        if let raw = try container.decodeIfPresent(String.self, forKey: .regionMode) {
            regionMode = CaptureRegionMode(rawValue: raw) ?? .auto
        } else {
            regionMode = .auto
        }
    }

    var normalizedTop: Double {
        min(max(bandTopPercent, 0), 100 - CaptionFloatConfig.minimumBandHeightPercent) / 100.0
    }

    var normalizedBottom: Double {
        let bottom = min(max(bandBottomPercent, CaptionFloatConfig.minimumBandHeightPercent), 100)
        let top = min(max(bandTopPercent, 0), 100 - CaptionFloatConfig.minimumBandHeightPercent)
        return max(bottom, top + CaptionFloatConfig.minimumBandHeightPercent) / 100.0
    }

    /// Settings as stored by the main app. With a free Apple ID there is no App Group,
    /// so this falls back to the app's own defaults; the broadcast extension then
    /// receives these values over the loopback link instead.
    static func load() -> CaptureSettings {
        migrateOCRDefaultIfNeeded()
        return read(from: AppGroupResolver.sharedDefaults())
    }

    /// Settings used by the broadcast extension: the copy last pushed over the
    /// loopback link if there is one, otherwise whatever is stored locally / in the App Group.
    static func loadForExtension() -> CaptureSettings {
        if !AppGroupResolver.hasSharedContainer(), let cached = cachedLoopbackSettings() {
            return cached
        }
        return load()
    }

    static func cachedLoopbackSettings() -> CaptureSettings? {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: SharedDefaultsKey.loopbackSettingsCache) else { return nil }
        return try? JSONDecoder().decode(CaptureSettings.self, from: data)
    }

    static func cacheLoopbackSettings(_ settings: CaptureSettings) {
        if let data = try? JSONEncoder().encode(settings.clamped()) {
            UserDefaults.standard.set(data, forKey: SharedDefaultsKey.loopbackSettingsCache)
        }
    }

    private static func read(from defaults: UserDefaults) -> CaptureSettings {
        var settings = CaptureSettings.default
        if defaults.object(forKey: SharedDefaultsKey.bandTopPercent) != nil {
            settings.bandTopPercent = defaults.double(forKey: SharedDefaultsKey.bandTopPercent)
        }
        if defaults.object(forKey: SharedDefaultsKey.bandBottomPercent) != nil {
            settings.bandBottomPercent = defaults.double(forKey: SharedDefaultsKey.bandBottomPercent)
        }
        if defaults.object(forKey: SharedDefaultsKey.ocrAccurate) != nil {
            settings.ocrAccurate = defaults.bool(forKey: SharedDefaultsKey.ocrAccurate)
        }
        if let raw = defaults.string(forKey: SharedDefaultsKey.regionMode) {
            settings.regionMode = CaptureRegionMode(rawValue: raw) ?? .auto
        }
        return settings.clamped()
    }

    /// Version 1 defaulted to fast OCR, which is unreliable for Japanese. Switch
    /// existing installs to accurate OCR once; later user changes are kept.
    private static func migrateOCRDefaultIfNeeded() {
        let defaults = AppGroupResolver.sharedDefaults()
        if defaults.integer(forKey: SharedDefaultsKey.ocrDefaultsVersion) < 2 {
            defaults.set(true, forKey: SharedDefaultsKey.ocrAccurate)
            defaults.set(2, forKey: SharedDefaultsKey.ocrDefaultsVersion)
        }
    }

    func save() {
        let clamped = clamped()
        let defaults = AppGroupResolver.sharedDefaults()
        defaults.set(clamped.bandTopPercent, forKey: SharedDefaultsKey.bandTopPercent)
        defaults.set(clamped.bandBottomPercent, forKey: SharedDefaultsKey.bandBottomPercent)
        defaults.set(clamped.ocrAccurate, forKey: SharedDefaultsKey.ocrAccurate)
        defaults.set(clamped.regionMode.rawValue, forKey: SharedDefaultsKey.regionMode)
        defaults.set(2, forKey: SharedDefaultsKey.ocrDefaultsVersion)
        defaults.synchronize()
        DarwinBridge.shared.post(CaptionFloatConfig.settingsDarwinName)
        NotificationCenter.default.post(name: .captureSettingsDidChange, object: nil)
    }

    func clamped() -> CaptureSettings {
        var copy = self
        copy.bandTopPercent = min(max(copy.bandTopPercent, 0), 100 - CaptionFloatConfig.minimumBandHeightPercent)
        copy.bandBottomPercent = min(max(copy.bandBottomPercent, CaptionFloatConfig.minimumBandHeightPercent), 100)
        if copy.bandBottomPercent < copy.bandTopPercent + CaptionFloatConfig.minimumBandHeightPercent {
            copy.bandBottomPercent = min(100, copy.bandTopPercent + CaptionFloatConfig.minimumBandHeightPercent)
        }
        if copy.bandTopPercent > copy.bandBottomPercent - CaptionFloatConfig.minimumBandHeightPercent {
            copy.bandTopPercent = max(0, copy.bandBottomPercent - CaptionFloatConfig.minimumBandHeightPercent)
        }
        return copy
    }
}

extension Notification.Name {
    static let captureSettingsDidChange = Notification.Name("captionfloat.captureSettingsDidChange")
}
