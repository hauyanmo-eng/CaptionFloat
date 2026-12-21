import Foundation

enum AppGroupResolver {
    static var configuredIdentifier: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: CaptionFloatConfig.appGroupInfoPlistKey) as? String,
           !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return value
        }
        return CaptionFloatConfig.defaultAppGroupIdentifier
    }

    static func resolvedIdentifier() -> String {
        let configured = configuredIdentifier
        let provisioned = provisionedApplicationGroups()

        if provisioned.contains(configured), containerURL(for: configured) != nil {
            return configured
        }

        let prefixed = provisioned.filter { group in
            group == configured || group.hasPrefix(configured + ".")
        }
        if let match = prefixed.first(where: { containerURL(for: $0) != nil }) {
            return match
        }
        if let match = prefixed.first {
            return match
        }

        if let captionGroup = provisioned.first(where: { $0.localizedCaseInsensitiveContains("captionfloat") && containerURL(for: $0) != nil }) {
            return captionGroup
        }

        if containerURL(for: configured) != nil {
            return configured
        }

        if let firstLive = provisioned.first(where: { containerURL(for: $0) != nil }) {
            return firstLive
        }

        return configured
    }

    static func containerURL() -> URL? {
        containerURL(for: resolvedIdentifier())
    }

    static func sharedDefaults() -> UserDefaults {
        UserDefaults(suiteName: resolvedIdentifier()) ?? .standard
    }

    static func hasSharedContainer() -> Bool {
        containerURL() != nil
    }

    private static func containerURL(for identifier: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    static func provisionedApplicationGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        guard let plist = provisioningPlist(from: data) else {
            return []
        }
        let entitlements = plist["Entitlements"] as? [String: Any]
        let groups = entitlements?["com.apple.security.application-groups"] as? [String]
        return groups ?? []
    }

    private static func provisioningPlist(from data: Data) -> [String: Any]? {
        guard let ascii = String(data: data, encoding: .isoLatin1) ?? String(data: data, encoding: .ascii) else {
            return nil
        }
        guard let start = ascii.range(of: "<?xml"),
              let end = ascii.range(of: "</plist>") else {
            return nil
        }
        let xml = String(ascii[start.lowerBound..<end.upperBound])
        guard let xmlData = xml.data(using: .utf8) else {
            return nil
        }
        return (try? PropertyListSerialization.propertyList(from: xmlData, options: [], format: nil)) as? [String: Any]
    }
}
