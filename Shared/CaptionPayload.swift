import Foundation

struct CaptionPayload: Codable, Equatable {
    var sequence: Int
    var japanese: String
    var timestamp: TimeInterval
    var broadcastActive: Bool

    static let empty = CaptionPayload(sequence: 0, japanese: "", timestamp: 0, broadcastActive: false)
}

struct BroadcastStatusPayload: Codable, Equatable {
    var active: Bool
    var timestamp: TimeInterval
    var lastError: String?
}

enum CaptionIPC {
    static func captionFileURL() -> URL? {
        AppGroupResolver.containerURL()?.appendingPathComponent(CaptionFloatConfig.captionFileName)
    }

    static func statusFileURL() -> URL? {
        AppGroupResolver.containerURL()?.appendingPathComponent(CaptionFloatConfig.statusFileName)
    }

    static func writeCaption(_ payload: CaptionPayload) {
        write(payload, to: captionFileURL())
        DarwinBridge.shared.post(CaptionFloatConfig.captionDarwinName)
    }

    static func readCaption() -> CaptionPayload {
        read(CaptionPayload.self, from: captionFileURL()) ?? .empty
    }

    static func writeStatus(_ payload: BroadcastStatusPayload) {
        write(payload, to: statusFileURL())
    }

    static func readStatus() -> BroadcastStatusPayload {
        read(BroadcastStatusPayload.self, from: statusFileURL())
            ?? BroadcastStatusPayload(active: false, timestamp: 0, lastError: nil)
    }

    private static func write<T: Encodable>(_ value: T, to url: URL?) {
        guard let url else { return }
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: [.atomic])
        } catch {
            // Shared-container writes can fail if the App Group was stripped during sideload.
        }
    }

    private static func read<T: Decodable>(_ type: T.Type, from url: URL?) -> T? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
