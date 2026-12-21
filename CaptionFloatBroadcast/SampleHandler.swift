import ReplayKit
import CoreMedia
import CoreVideo
import Foundation

final class SampleHandler: RPBroadcastSampleHandler {
    private let processor = CaptionFrameProcessor()
    private let loopback = LoopbackCaptionClient()
    private var sequence = 0
    private var lastPublishedText = ""
    private var settingsObserver: UUID?

    override init() {
        super.init()
        loopback.onSettings = { [weak self] settings in
            self?.processor.applyRemoteSettings(settings)
        }
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        processor.reloadSettings()
        lastPublishedText = ""
        sequence = 0

        // Local link to the main app (works even when a free Apple ID strips the App Group).
        loopback.start()

        let status = BroadcastStatusPayload(active: true, timestamp: Date().timeIntervalSince1970, lastError: nil)
        let initial = CaptionPayload(sequence: 0, japanese: "", timestamp: Date().timeIntervalSince1970, broadcastActive: true)
        if AppGroupResolver.hasSharedContainer() {
            CaptionIPC.writeStatus(status)
            CaptionIPC.writeCaption(initial)
        }
        loopback.send(.status(active: true))
        loopback.send(.caption(initial))
        DarwinBridge.shared.post(CaptionFloatConfig.broadcastStartedDarwinName)

        settingsObserver = DarwinBridge.shared.observe(CaptionFloatConfig.settingsDarwinName) { [weak self] in
            // Only meaningful when the App Group is shared; otherwise settings arrive over the loopback link.
            guard AppGroupResolver.hasSharedContainer() else { return }
            self?.processor.reloadSettings()
        }
    }

    override func broadcastPaused() {
        processor.resetChangeDetector()
    }

    override func broadcastResumed() {
        processor.reloadSettings()
        processor.resetChangeDetector()
    }

    override func broadcastFinished() {
        if let settingsObserver {
            DarwinBridge.shared.remove(settingsObserver, name: CaptionFloatConfig.settingsDarwinName)
        }
        settingsObserver = nil
        processor.shutdown()
        let finalCaption = CaptionPayload(
            sequence: sequence + 1,
            japanese: "",
            timestamp: Date().timeIntervalSince1970,
            broadcastActive: false
        )
        if AppGroupResolver.hasSharedContainer() {
            CaptionIPC.writeCaption(finalCaption)
            CaptionIPC.writeStatus(
                BroadcastStatusPayload(active: false, timestamp: Date().timeIntervalSince1970, lastError: nil)
            )
        }
        loopback.stop(finalMessages: [.caption(finalCaption), .status(active: false)])
        DarwinBridge.shared.post(CaptionFloatConfig.broadcastStoppedDarwinName)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        autoreleasepool {
            processor.process(sampleBuffer: sampleBuffer) { [weak self] text in
                self?.publish(text)
            }
        }
    }

    private func publish(_ text: String) {
        let normalized = CaptionFrameProcessor.normalize(text)
        guard normalized != lastPublishedText else { return }
        lastPublishedText = normalized
        sequence += 1
        let payload = CaptionPayload(
            sequence: sequence,
            japanese: normalized,
            timestamp: Date().timeIntervalSince1970,
            broadcastActive: true
        )
        if AppGroupResolver.hasSharedContainer() {
            CaptionIPC.writeCaption(payload)
        }
        loopback.send(.caption(payload))
    }
}
