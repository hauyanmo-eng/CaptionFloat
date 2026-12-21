import Foundation
import Network

// MARK: - Wire protocol

/// One newline-delimited JSON message on the loopback link.
struct LoopbackMessage: Codable {
    enum Kind: String, Codable {
        case hello
        case status
        case caption
        case heartbeat
        case settings
    }

    var type: Kind
    var active: Bool?
    var sequence: Int?
    var japanese: String?
    var timestamp: TimeInterval?
    var broadcastActive: Bool?
    var settings: CaptureSettings?

    static func status(active: Bool) -> LoopbackMessage {
        LoopbackMessage(type: .status, active: active, timestamp: Date().timeIntervalSince1970, broadcastActive: active)
    }

    static func caption(_ payload: CaptionPayload) -> LoopbackMessage {
        LoopbackMessage(
            type: .caption,
            sequence: payload.sequence,
            japanese: payload.japanese,
            timestamp: payload.timestamp,
            broadcastActive: payload.broadcastActive
        )
    }

    static func heartbeat(active: Bool) -> LoopbackMessage {
        LoopbackMessage(type: .heartbeat, active: active, timestamp: Date().timeIntervalSince1970, broadcastActive: active)
    }

    static func settings(_ settings: CaptureSettings) -> LoopbackMessage {
        LoopbackMessage(type: .settings, timestamp: Date().timeIntervalSince1970, settings: settings)
    }

    static func hello() -> LoopbackMessage {
        LoopbackMessage(type: .hello, timestamp: Date().timeIntervalSince1970)
    }

    func encodedLine() -> Data? {
        guard var data = try? JSONEncoder().encode(self) else { return nil }
        data.append(0x0A)
        return data
    }
}

/// Splits a TCP byte stream into newline-delimited JSON messages.
struct LoopbackLineBuffer {
    private var buffer = Data()
    private let maxLineLength = 256 * 1024

    mutating func append(_ data: Data) -> [LoopbackMessage] {
        buffer.append(data)
        var messages: [LoopbackMessage] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            if line.isEmpty { continue }
            if let message = try? JSONDecoder().decode(LoopbackMessage.self, from: line) {
                messages.append(message)
            }
        }
        if buffer.count > maxLineLength {
            buffer.removeAll(keepingCapacity: false)
        }
        return messages
    }
}

enum LoopbackParameters {
    static func make() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 5
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 2
        let parameters = NWParameters(tls: nil, tcp: tcp)
        // Loopback only: traffic never leaves the device, so Local Network privacy does not apply.
        parameters.requiredInterfaceType = .loopback
        parameters.includePeerToPeer = false
        // Bind the listener to 127.0.0.1 specifically (ignored by outgoing connections).
        return parameters
    }

    static var port: NWEndpoint.Port {
        NWEndpoint.Port(rawValue: CaptionFloatConfig.loopbackPort) ?? .any
    }
}

// MARK: - Main app side (server)

/// Runs inside the main app. Listens on 127.0.0.1:<loopbackPort> and receives
/// status, caption and heartbeat messages from the broadcast extension, and
/// pushes capture settings back to it.
final class LoopbackCaptionServer {
    var onCaption: ((CaptionPayload) -> Void)?
    var onStatus: ((Bool) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?
    var onListenerState: ((String) -> Void)?
    var settingsProvider: (() -> CaptureSettings)?

    private let queue = DispatchQueue(label: "com.captionfloat.loopback.server")
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private var buffers: [ObjectIdentifier: LoopbackLineBuffer] = [:]
    private var lastSeen: [ObjectIdentifier: Date] = [:]
    private var restartScheduled = false
    private var staleTimer: DispatchSourceTimer?
    private var started = false
    private var connected = false
    private var broadcastActive = false

    func start() {
        queue.async { [self] in
            guard !started else { return }
            started = true
            startListener()
            startStaleTimer()
        }
    }

    /// Push the latest capture settings to every connected broadcast extension.
    func pushSettings(_ settings: CaptureSettings) {
        queue.async { [self] in
            guard let line = LoopbackMessage.settings(settings).encodedLine() else { return }
            for client in clients.values where client.state == .ready {
                client.send(content: line, completion: .contentProcessed { _ in })
            }
        }
    }

    private func startListener() {
        listener?.cancel()
        listener = nil
        do {
            // requiredInterfaceType = .loopback keeps the listener on the loopback interface only.
            let newListener = try NWListener(using: LoopbackParameters.make(), on: LoopbackParameters.port)
            newListener.stateUpdateHandler = { [weak self] state in
                self?.handleListenerState(state)
            }
            newListener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener = newListener
            newListener.start(queue: queue)
        } catch {
            report("Could not start local link: \(error.localizedDescription)")
            scheduleRestart()
        }
    }

    private func handleListenerState(_ state: NWListener.State) {
        switch state {
        case .ready:
            report("Listening on 127.0.0.1:\(CaptionFloatConfig.loopbackPort)")
        case .waiting(let error):
            report("Waiting: \(error.localizedDescription)")
        case .failed(let error):
            report("Failed: \(error.localizedDescription)")
            scheduleRestart()
        case .cancelled:
            break
        default:
            break
        }
    }

    private func scheduleRestart() {
        guard !restartScheduled else { return }
        restartScheduled = true
        queue.asyncAfter(deadline: .now() + 1.5) { [self] in
            restartScheduled = false
            guard started else { return }
            startListener()
        }
    }

    private func report(_ text: String) {
        let callback = onListenerState
        DispatchQueue.main.async { callback?(text) }
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        clients[id] = connection
        buffers[id] = LoopbackLineBuffer()
        lastSeen[id] = Date()
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.lastSeen[id] = Date()
                self.sendSettings(to: connection)
                self.updateConnected()
            case .failed, .cancelled:
                self.drop(id)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(on: connection, id: id)
    }

    private func receive(on connection: NWConnection, id: ObjectIdentifier) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.lastSeen[id] = Date()
                var lineBuffer = self.buffers[id] ?? LoopbackLineBuffer()
                let messages = lineBuffer.append(data)
                self.buffers[id] = lineBuffer
                for message in messages {
                    self.handle(message, from: connection)
                }
            }
            if isComplete || error != nil {
                connection.cancel()
                self.drop(id)
                return
            }
            self.receive(on: connection, id: id)
        }
    }

    private func handle(_ message: LoopbackMessage, from connection: NWConnection) {
        switch message.type {
        case .hello:
            sendSettings(to: connection)
        case .status:
            let active = message.active ?? false
            setBroadcastActive(active)
        case .caption:
            let payload = CaptionPayload(
                sequence: message.sequence ?? 0,
                japanese: message.japanese ?? "",
                timestamp: message.timestamp ?? Date().timeIntervalSince1970,
                broadcastActive: message.broadcastActive ?? true
            )
            if payload.broadcastActive && !broadcastActive {
                setBroadcastActive(true)
            }
            let callback = onCaption
            DispatchQueue.main.async { callback?(payload) }
        case .heartbeat:
            if let active = message.active ?? message.broadcastActive, active != broadcastActive {
                setBroadcastActive(active)
            }
        case .settings:
            break
        }
    }

    private func sendSettings(to connection: NWConnection) {
        guard let provider = settingsProvider else { return }
        DispatchQueue.main.async { [weak self] in
            let settings = provider()
            self?.queue.async {
                guard connection.state == .ready, let line = LoopbackMessage.settings(settings).encodedLine() else { return }
                connection.send(content: line, completion: .contentProcessed { _ in })
            }
        }
    }

    private func drop(_ id: ObjectIdentifier) {
        guard clients[id] != nil else { return }
        clients[id]?.cancel()
        clients[id] = nil
        buffers[id] = nil
        lastSeen[id] = nil
        updateConnected()
        if clients.isEmpty && broadcastActive {
            setBroadcastActive(false)
        }
    }

    private func updateConnected() {
        let anyReady = clients.values.contains { $0.state == .ready }
        guard anyReady != connected else { return }
        connected = anyReady
        let callback = onConnectionChange
        DispatchQueue.main.async { callback?(anyReady) }
    }

    private func setBroadcastActive(_ active: Bool) {
        broadcastActive = active
        let callback = onStatus
        DispatchQueue.main.async { callback?(active) }
    }

    private func startStaleTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now = Date()
            for (id, seen) in Array(self.lastSeen) where now.timeIntervalSince(seen) > CaptionFloatConfig.loopbackStaleTimeout + 4 {
                self.clients[id]?.cancel()
                self.drop(id)
            }
        }
        timer.resume()
        staleTimer = timer
    }
}

// MARK: - Broadcast extension side (client)

/// Runs inside the broadcast extension. Connects to the main app on
/// 127.0.0.1:<loopbackPort>, reconnects automatically, sends captions and
/// heartbeats, and receives capture settings.
private final class LoopbackSendCounter {
    var remaining: Int
    init(_ value: Int) { remaining = value }
}

final class LoopbackCaptionClient {
    var onSettings: ((CaptureSettings) -> Void)?

    private let queue = DispatchQueue(label: "com.captionfloat.loopback.client")
    private var connection: NWConnection?
    private var buffer = LoopbackLineBuffer()
    private var running = false
    private var ready = false
    private var reconnectScheduled = false
    private var pendingLines: [Data] = []
    private var heartbeatTimer: DispatchSourceTimer?
    private var broadcastActive = false
    private var lastConnectAttempt = Date.distantPast
    private let maxPendingLines = 8

    func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            broadcastActive = true
            connect()
            startHeartbeat()
        }
    }

    func stop(finalMessages: [LoopbackMessage]) {
        queue.async { [self] in
            broadcastActive = false
            running = false
            heartbeatTimer?.cancel()
            heartbeatTimer = nil
            let lines = finalMessages.compactMap { $0.encodedLine() }
            guard let connection, ready else {
                cleanupConnection()
                return
            }
            let counter = LoopbackSendCounter(lines.count)
            if counter.remaining == 0 {
                cleanupConnection()
                return
            }
            for line in lines {
                connection.send(content: line, completion: .contentProcessed { [weak self] _ in
                    self?.queue.async {
                        counter.remaining -= 1
                        if counter.remaining == 0 {
                            self?.cleanupConnection()
                        }
                    }
                })
            }
            // Make sure the socket is closed even if a send never completes.
            queue.asyncAfter(deadline: .now() + 1.0) { [self] in
                cleanupConnection()
            }
        }
    }

    func send(_ message: LoopbackMessage) {
        queue.async { [self] in
            guard let line = message.encodedLine() else { return }
            if let connection, ready {
                connection.send(content: line, completion: .contentProcessed { _ in })
            } else {
                pendingLines.append(line)
                if pendingLines.count > maxPendingLines {
                    pendingLines.removeFirst(pendingLines.count - maxPendingLines)
                }
            }
        }
    }

    private func connect() {
        guard running else { return }
        cleanupConnection()
        lastConnectAttempt = Date()
        let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: LoopbackParameters.port)
        let newConnection = NWConnection(to: endpoint, using: LoopbackParameters.make())
        connection = newConnection
        buffer = LoopbackLineBuffer()
        newConnection.stateUpdateHandler = { [weak self, weak newConnection] state in
            guard let self, let newConnection, newConnection === self.connection else { return }
            switch state {
            case .ready:
                self.ready = true
                if let hello = LoopbackMessage.hello().encodedLine() {
                    newConnection.send(content: hello, completion: .contentProcessed { _ in })
                }
                if let status = LoopbackMessage.status(active: self.broadcastActive).encodedLine() {
                    newConnection.send(content: status, completion: .contentProcessed { _ in })
                }
                for line in self.pendingLines {
                    newConnection.send(content: line, completion: .contentProcessed { _ in })
                }
                self.pendingLines.removeAll()
                self.receive(on: newConnection)
            case .waiting:
                // Nothing is listening yet (main app not open). Retry with a fresh connection.
                self.ready = false
                self.scheduleReconnect(after: 0.7)
            case .failed:
                self.ready = false
                self.scheduleReconnect(after: 0.5)
            case .cancelled:
                self.ready = false
            default:
                break
            }
        }
        newConnection.start(queue: queue)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self, weak connection] data, _, isComplete, error in
            guard let self, let connection, connection === self.connection else { return }
            if let data, !data.isEmpty {
                for message in self.buffer.append(data) where message.type == .settings {
                    if let settings = message.settings {
                        CaptureSettings.cacheLoopbackSettings(settings)
                        let callback = self.onSettings
                        DispatchQueue.main.async { callback?(settings) }
                    }
                }
            }
            if isComplete || error != nil {
                self.ready = false
                self.scheduleReconnect(after: 0.3)
                return
            }
            self.receive(on: connection)
        }
    }

    private func scheduleReconnect(after delay: TimeInterval) {
        guard running, !reconnectScheduled else { return }
        reconnectScheduled = true
        queue.asyncAfter(deadline: .now() + delay) { [self] in
            reconnectScheduled = false
            guard running else { return }
            connect()
        }
    }

    private func cleanupConnection() {
        if let connection {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        connection = nil
        ready = false
    }

    private func startHeartbeat() {
        heartbeatTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let interval = CaptionFloatConfig.loopbackHeartbeatInterval
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            if let connection = self.connection, self.ready {
                if let line = LoopbackMessage.heartbeat(active: self.broadcastActive).encodedLine() {
                    connection.send(content: line, completion: .contentProcessed { _ in })
                }
            } else if self.connection == nil || Date().timeIntervalSince(self.lastConnectAttempt) > 3 {
                // Watchdog in case a state callback was missed.
                self.scheduleReconnect(after: 0.1)
            }
        }
        timer.resume()
        heartbeatTimer = timer
    }
}
