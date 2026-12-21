import Foundation

final class DarwinBridge {
    static let shared = DarwinBridge()

    private var handlers: [String: [UUID: () -> Void]] = [:]
    private let lock = NSLock()
    private var observedNames: Set<String> = []

    private init() {}

    func post(_ name: String) {
        let cfName = CFNotificationName(name as CFString)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            cfName,
            nil,
            nil,
            true
        )
    }

    @discardableResult
    func observe(_ name: String, handler: @escaping () -> Void) -> UUID {
        let token = UUID()
        lock.lock()
        handlers[name, default: [:]][token] = handler
        let shouldRegister = !observedNames.contains(name)
        if shouldRegister {
            observedNames.insert(name)
        }
        lock.unlock()

        if shouldRegister {
            let observer = Unmanaged.passUnretained(self).toOpaque()
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                observer,
                { _, observer, cfName, _, _ in
                    guard let observer, let cfName else { return }
                    let bridge = Unmanaged<DarwinBridge>.fromOpaque(observer).takeUnretainedValue()
                    let raw = cfName.rawValue as String
                    bridge.dispatch(raw)
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
        return token
    }

    func remove(_ token: UUID, name: String) {
        lock.lock()
        handlers[name]?[token] = nil
        lock.unlock()
    }

    private func dispatch(_ name: String) {
        lock.lock()
        let callbacks = Array((handlers[name] ?? [:]).values)
        lock.unlock()
        callbacks.forEach { $0() }
    }
}
