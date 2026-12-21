import Foundation

enum CaptionFloatConfig {
    static let defaultAppGroupIdentifier = "group.com.captionfloat.shared"
    static let appGroupInfoPlistKey = "CaptionFloatAppGroupIdentifier"
    static let broadcastExtensionInfoPlistKey = "CaptionFloatBroadcastExtensionBundleID"
    static let defaultBroadcastExtensionBundleID = "com.captionfloat.app.broadcast"

    static let captionFileName = "live-caption.json"
    static let statusFileName = "broadcast-status.json"

    static let captionDarwinName = "com.captionfloat.caption.updated"
    static let settingsDarwinName = "com.captionfloat.settings.updated"
    static let broadcastStartedDarwinName = "com.captionfloat.broadcast.started"
    static let broadcastStoppedDarwinName = "com.captionfloat.broadcast.stopped"

    static let sourceLanguageIdentifier = "ja"
    static let targetLanguageIdentifier = "zh-Hant"
    static let visionRecognitionLanguage = "ja-JP"

    static let defaultBandTopPercent = 75.0
    static let defaultBandBottomPercent = 100.0
    static let minimumBandHeightPercent = 8.0
    static let frameInterval: TimeInterval = 0.22
    static let forcedOCRInterval: TimeInterval = 1.6
    static let pixelDiffThreshold = 6.5
    static let ocrConfidenceFloor: Float = 0.28
}

enum SharedDefaultsKey {
    static let bandTopPercent = "bandTopPercent"
    static let bandBottomPercent = "bandBottomPercent"
    static let ocrAccurate = "ocrAccurate"
    static let fontSize = "fontSize"
    static let backgroundRed = "backgroundRed"
    static let backgroundGreen = "backgroundGreen"
    static let backgroundBlue = "backgroundBlue"
    static let backgroundOpacity = "backgroundOpacity"
    static let textRed = "textRed"
    static let textGreen = "textGreen"
    static let textBlue = "textBlue"
    static let showOriginalJapanese = "showOriginalJapanese"
}
