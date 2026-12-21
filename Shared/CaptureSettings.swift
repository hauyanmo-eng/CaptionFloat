import Foundation

struct CaptureSettings: Equatable {
    var bandTopPercent: Double
    var bandBottomPercent: Double
    var ocrAccurate: Bool

    static let `default` = CaptureSettings(
        bandTopPercent: CaptionFloatConfig.defaultBandTopPercent,
        bandBottomPercent: CaptionFloatConfig.defaultBandBottomPercent,
        ocrAccurate: false
    )

    var normalizedTop: Double {
        min(max(bandTopPercent, 0), 100 - CaptionFloatConfig.minimumBandHeightPercent) / 100.0
    }

    var normalizedBottom: Double {
        let bottom = min(max(bandBottomPercent, CaptionFloatConfig.minimumBandHeightPercent), 100)
        let top = min(max(bandTopPercent, 0), 100 - CaptionFloatConfig.minimumBandHeightPercent)
        return max(bottom, top + CaptionFloatConfig.minimumBandHeightPercent) / 100.0
    }

    static func load() -> CaptureSettings {
        let defaults = AppGroupResolver.sharedDefaults()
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
        return settings.clamped()
    }

    func save() {
        let clamped = clamped()
        let defaults = AppGroupResolver.sharedDefaults()
        defaults.set(clamped.bandTopPercent, forKey: SharedDefaultsKey.bandTopPercent)
        defaults.set(clamped.bandBottomPercent, forKey: SharedDefaultsKey.bandBottomPercent)
        defaults.set(clamped.ocrAccurate, forKey: SharedDefaultsKey.ocrAccurate)
        defaults.synchronize()
        DarwinBridge.shared.post(CaptionFloatConfig.settingsDarwinName)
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
