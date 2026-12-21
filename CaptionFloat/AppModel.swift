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

    private var captionObserver: UUID?
    private var startedObserver: UUID?
    private var stoppedObserver: UUID?
    private var pollTimer: Timer?
    private var lastSequence = -1
    private var didStart = false
    private var cancellables: Set<AnyCancellable> = []

    init() {
        translator.onTranslation = { [weak self] japanese, chinese in
            guard let self else { return }
            self.japaneseCaption = japanese
            self.chineseCaption = chinese
            self.pip.update(japanese: japanese, chinese: chinese)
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
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        translator.start()
        pip.ensureHostViewInHierarchy()
        pip.apply(settings: settings)
        pip.update(japanese: "", chinese: "啟動浮動字幕後，這裡會顯示繁體中文翻譯。")
        refreshSharedState()
        listenForIPC()
        startPolling()
        ingestLatestCaption()
    }

    func refreshSharedState() {
        sharedContainerReady = AppGroupResolver.hasSharedContainer()
        resolvedAppGroup = AppGroupResolver.resolvedIdentifier()
        let status = CaptionIPC.readStatus()
        broadcastActive = status.active
    }

    func startFloatingWindow() {
        pip.apply(settings: settings)
        pip.start()
    }

    func stopFloatingWindow() {
        pip.stop()
    }

    private func listenForIPC() {
        captionObserver = DarwinBridge.shared.observe(CaptionFloatConfig.captionDarwinName) { [weak self] in
            DispatchQueue.main.async {
                self?.ingestLatestCaption()
            }
        }
        startedObserver = DarwinBridge.shared.observe(CaptionFloatConfig.broadcastStartedDarwinName) { [weak self] in
            DispatchQueue.main.async {
                self?.broadcastActive = true
                self?.refreshSharedState()
            }
        }
        stoppedObserver = DarwinBridge.shared.observe(CaptionFloatConfig.broadcastStoppedDarwinName) { [weak self] in
            DispatchQueue.main.async {
                self?.broadcastActive = false
                self?.ingestLatestCaption()
            }
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.ingestLatestCaption()
                self?.broadcastActive = CaptionIPC.readStatus().active
            }
        }
    }

    private func ingestLatestCaption() {
        let payload = CaptionIPC.readCaption()
        guard payload.sequence != lastSequence else { return }
        lastSequence = payload.sequence
        lastCaptionTime = Date()
        broadcastActive = payload.broadcastActive || CaptionIPC.readStatus().active
        japaneseCaption = payload.japanese
        translator.translate(payload.japanese)
        if payload.japanese.isEmpty {
            chineseCaption = ""
            pip.update(japanese: "", chinese: broadcastActive ? "等待日文字幕…" : "螢幕擷取已停止")
        }
    }
}
