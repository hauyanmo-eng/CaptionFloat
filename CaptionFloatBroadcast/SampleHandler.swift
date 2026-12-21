import ReplayKit
import CoreMedia
import CoreVideo
import Foundation

final class SampleHandler: RPBroadcastSampleHandler {
    private let processor = CaptionFrameProcessor()
    private var sequence = 0
    private var lastPublishedText = ""
    private var settingsObserver: UUID?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        processor.reloadSettings()
        lastPublishedText = ""
        sequence = 0
        CaptionIPC.writeStatus(
            BroadcastStatusPayload(active: true, timestamp: Date().timeIntervalSince1970, lastError: nil)
        )
        CaptionIPC.writeCaption(
            CaptionPayload(sequence: 0, japanese: "", timestamp: Date().timeIntervalSince1970, broadcastActive: true)
        )
        DarwinBridge.shared.post(CaptionFloatConfig.broadcastStartedDarwinName)

        settingsObserver = DarwinBridge.shared.observe(CaptionFloatConfig.settingsDarwinName) { [weak self] in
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
        CaptionIPC.writeCaption(
            CaptionPayload(
                sequence: sequence + 1,
                japanese: "",
                timestamp: Date().timeIntervalSince1970,
                broadcastActive: false
            )
        )
        CaptionIPC.writeStatus(
            BroadcastStatusPayload(active: false, timestamp: Date().timeIntervalSince1970, lastError: nil)
        )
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
        CaptionIPC.writeCaption(
            CaptionPayload(
                sequence: sequence,
                japanese: normalized,
                timestamp: Date().timeIntervalSince1970,
                broadcastActive: true
            )
        )
    }
}
