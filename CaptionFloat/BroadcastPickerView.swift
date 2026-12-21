import ReplayKit
import SwiftUI
import UIKit

enum BroadcastExtensionLocator {
    static func preferredBundleIdentifier() -> String {
        if let pluginsURL = Bundle.main.builtInPlugInsURL,
           let items = try? FileManager.default.contentsOfDirectory(at: pluginsURL, includingPropertiesForKeys: nil),
           let appex = items.first(where: { $0.pathExtension == "appex" }),
           let bundle = Bundle(url: appex),
           let identifier = bundle.bundleIdentifier,
           !identifier.isEmpty {
            return identifier
        }
        if let configured = Bundle.main.object(forInfoDictionaryKey: CaptionFloatConfig.broadcastExtensionInfoPlistKey) as? String,
           !configured.isEmpty {
            if let mainID = Bundle.main.bundleIdentifier, configured.hasPrefix("com.captionfloat.app") {
                return mainID + ".broadcast"
            }
            return configured
        }
        return (Bundle.main.bundleIdentifier ?? "com.captionfloat.app") + ".broadcast"
    }
}

struct BroadcastPickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 68, height: 68))
        picker.preferredExtension = BroadcastExtensionLocator.preferredBundleIdentifier()
        picker.showsMicrophoneButton = false
        picker.backgroundColor = .clear
        if let button = picker.subviews.compactMap({ $0 as? UIButton }).first {
            button.imageView?.tintColor = .white
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = BroadcastExtensionLocator.preferredBundleIdentifier()
        uiView.showsMicrophoneButton = false
    }
}
