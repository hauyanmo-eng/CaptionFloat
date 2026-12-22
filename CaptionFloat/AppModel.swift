import Combine
import Foundation
import UIKit

@MainActor
final class AppModel: ObservableObject {
    let settings = OverlaySettings()
    let translator = LiveTranslator()
    let pip = PictureInPictureSession()

    @Published var japaneseCaption = ""
    @Published var chineseCaption = ""
    @Published var broadcastActive = false
    @Published var sharedContainerReady = AppGroupResolver.hasSharedContainer()
    @Published var resolvedAppGroup = AppGroupResolver.resolvedIdentifier()
    @Published var lastCaptionTime: Date?
    /// True while the broadcast extension holds an open loopback connection to this app.
    @Published var loopbackConnected = false
    @Published var loopbackListenerState = "Starting…"

    private let loopbackServer = LoopbackCaptionServer()
    private var loopbackBroadcastActive = false
    private var loopbackLastSequence = -1
    private var captionObserver: UUID?
    private var startedObserver: UUID?
    private var stoppedObserver: UUID?
    private var pollTimer: Timer?
    private var lastSequence = -1
    private var didStart = false
    private var cancellables: Set<AnyCancellable> = []
    private var scroll = CaptionScrollBuffer()

    init() {
        translator.onTranslation = { [weak self] japanese, chinese in
            guard let self else { return }
            self.ingestTranslatedCaption(japanese: japanese, chinese: chinese)
        }

        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                DispatchQueue.main.async {
                    self.pip.apply(settings: self.settings)
                }
            }
            .store(in: &cancellables)

        pip.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        translator.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.pushCaptureSettings()
                }
            }
            .store(in: &cancellables)
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        translator.start()
        pip.ensureHostViewInHierarchy()
        pip.apply(settings: settings)
        pip.update(japanese: "", chinese: "啟動浮動字幕後，這裡會顯示繁體中文翻譯。")
        startLoopback()
        refreshSharedState()
        listenForIPC()
        startPolling()
        ingestLatestCaption()
    }

    var connectionMethodText: String {
        if sharedContainerReady {
            return loopbackConnected ? "\(resolvedAppGroup) + local link" : resolvedAppGroup
        }
        return "Local link (free Apple ID)"
    }

    var extensionLinkText: String {
        if loopbackConnected { return "Connected" }
        if sharedContainerReady && broadcastActive { return "Via App Group" }
        return "Not connected"
    }

    func refreshSharedState() {
        sharedContainerReady = AppGroupResolver.hasSharedContainer()
        resolvedAppGroup = AppGroupResolver.resolvedIdentifier()
        if sharedContainerReady {
            broadcastActive = CaptionIPC.readStatus().active || loopbackBroadcastActive
        } else {
            broadcastActive = loopbackBroadcastActive
        }
    }

    func startFloatingWindow() {
        pip.apply(settings: settings)
        pip.start()
    }

    func stopFloatingWindow() {
        pip.stop()
    }

    private func startLoopback() {
        loopbackServer.settingsProvider = { [weak self] in
            self?.settings.captureSettings ?? CaptureSettings.load()
        }
        loopbackServer.onListenerState = { [weak self] state in
            self?.loopbackListenerState = state
        }
        loopbackServer.onConnectionChange = { [weak self] connected in
            guard let self else { return }
            self.loopbackConnected = connected
            if connected {
                self.pushCaptureSettings()
            }
        }
        loopbackServer.onStatus = { [weak self] active in
            guard let self else { return }
            self.loopbackBroadcastActive = active
            self.refreshSharedState()
            if !active {
                self.scroll.reset()
                self.showIdleIfNeeded()
            }
        }
        loopbackServer.onCaption = { [weak self] payload in
            guard let self else { return }
            // A restarted broadcast resets its sequence counter; accept it as a new stream.
            if payload.sequence < self.loopbackLastSequence && payload.sequence <= 1 {
                self.loopbackLastSequence = -1
            }
            guard payload.sequence != self.loopbackLastSequence else { return }
            self.loopbackLastSequence = payload.sequence
            if payload.broadcastActive {
                self.loopbackBroadcastActive = true
            }
            self.apply(payload)
        }
        loopbackServer.start()
    }

    private func pushCaptureSettings() {
        loopbackServer.pushSettings(settings.captureSettings)
    }

    private func listenForIPC() {
        captionObserver = DarwinBridge.shared.observe(CaptionFloatConfig.captionDarwinName) { [weak self] in
            DispatchQueue.main.async {
                self?.ingestLatestCaption()
            }
        }
        startedObserver = DarwinBridge.shared.observe(CaptionFloatConfig.broadcastStartedDarwinName) { [weak self] in
            DispatchQueue.main.async {
                self?.refreshSharedState()
            }
        }
        stoppedObserver = DarwinBridge.shared.observe(CaptionFloatConfig.broadcastStoppedDarwinName) { [weak self] in
            DispatchQueue.main.async {
                self?.scroll.reset()
                self?.refreshSharedState()
                self?.ingestLatestCaption()
            }
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.ingestLatestCaption()
                self.refreshSharedState()
            }
        }
    }

    /// App Group path (optional). Skipped entirely when there is no shared container,
    /// so it can never overwrite captions that arrived over the loopback link.
    private func ingestLatestCaption() {
        guard AppGroupResolver.hasSharedContainer() else { return }
        // If the extension is talking over the loopback link, that stream is authoritative.
        guard !loopbackConnected else { return }
        let payload = CaptionIPC.readCaption()
        guard payload.sequence != lastSequence else { return }
        lastSequence = payload.sequence
        apply(payload)
    }

    private func apply(_ payload: CaptionPayload) {
        lastCaptionTime = Date()
        broadcastActive = payload.broadcastActive || (sharedContainerReady && CaptionIPC.readStatus().active) || loopbackBroadcastActive
        if !payload.broadcastActive {
            scroll.reset()
        }
        let source = CaptionSourceFilter.keepSourceLines(payload.japanese)
        japaneseCaption = scroll.isEmpty ? source : scroll.japaneseText
        translator.translate(source)
        if source.isEmpty {
            if scroll.isEmpty {
                chineseCaption = ""
                pip.update(japanese: "", chinese: broadcastActive ? "等待日文字幕…" : "螢幕擷取已停止")
            } else {
                japaneseCaption = scroll.japaneseText
                chineseCaption = scroll.chineseText
                pip.update(japanese: scroll.japaneseText, chinese: scroll.chineseText)
            }
        }
    }

    private func ingestTranslatedCaption(japanese: String, chinese: String) {
        if japanese.isEmpty {
            if scroll.isEmpty {
                japaneseCaption = ""
                chineseCaption = ""
                pip.update(japanese: "", chinese: broadcastActive ? "等待日文字幕…" : "螢幕擷取已停止")
            }
            return
        }
        scroll.ingest(japanese: japanese, chinese: chinese)
        japaneseCaption = scroll.japaneseText
        chineseCaption = scroll.chineseText
        pip.update(japanese: scroll.japaneseText, chinese: scroll.chineseText)
    }

    private func showIdleIfNeeded() {
        guard !broadcastActive else { return }
        scroll.reset()
        japaneseCaption = ""
        chineseCaption = ""
        pip.update(japanese: "", chinese: "螢幕擷取已停止")
    }
}
