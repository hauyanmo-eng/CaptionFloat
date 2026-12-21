import AVFoundation
import AVKit
import Combine
import CoreMedia
import UIKit

@MainActor
final class PictureInPictureSession: NSObject, ObservableObject {
    @Published var isActive = false
    @Published var isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published var lastError: String?

    let hostView = SampleBufferHostUIView(frame: CGRect(x: 0, y: 0, width: 640, height: 220))

    private var pipController: AVPictureInPictureController?
    private var renderSize = CGSize(width: 960, height: 320)
    private var japanese = ""
    private var chinese = ""
    private var snapshot = OverlaySettingsSnapshot(
        fontSize: 24,
        backgroundColor: UIColor.black.withAlphaComponent(0.62),
        textColor: .white,
        showOriginalJapanese: false
    )
    private var displayLink: CADisplayLink?
    private var timebase: CMTimebase?
    private let audioKeepAlive = SilentAudioKeepAlive()
    private var frameIndex: Int64 = 0

    override init() {
        super.init()
        configureTimebase()
        configureController()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStyleChange),
            name: .overlayStyleDidChange,
            object: nil
        )
    }

    func update(japanese: String, chinese: String) {
        self.japanese = japanese
        self.chinese = chinese
        enqueueCurrentFrame()
    }

    func apply(settings: OverlaySettings) {
        snapshot = OverlaySettingsSnapshot(
            fontSize: settings.fontSize,
            backgroundColor: settings.uiBackgroundColor,
            textColor: settings.uiTextColor,
            showOriginalJapanese: settings.showOriginalJapanese
        )
        enqueueCurrentFrame()
    }

    func ensureHostViewInHierarchy() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        guard let window else { return }
        if hostView.superview !== window {
            hostView.removeFromSuperview()
            window.addSubview(hostView)
        }
        hostView.frame = CGRect(x: 0, y: 0, width: 160, height: 54)
        hostView.isUserInteractionEnabled = false
        hostView.alpha = 0.02
        window.sendSubviewToBack(hostView)
    }

    func start() {
        lastError = nil
        guard isSupported else {
            lastError = "Picture in Picture is not supported on this device."
            return
        }
        ensureHostViewInHierarchy()
        audioKeepAlive.start()
        startDisplayLink()
        enqueueCurrentFrame()
        configureController()
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        pipController?.requiresLinearPlayback = true
        if pipController?.isPictureInPicturePossible == true {
            pipController?.startPictureInPicture()
        } else {
            // The controller sometimes needs a moment after the first frames are enqueued.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.pipController?.startPictureInPicture()
            }
        }
    }

    func stop() {
        pipController?.stopPictureInPicture()
        stopDisplayLink()
        audioKeepAlive.stop()
        isActive = false
    }

    @objc private func handleStyleChange() {
        enqueueCurrentFrame()
    }

    private func configureTimebase() {
        var created: CMTimebase?
        CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &created
        )
        if let created {
            CMTimebaseSetTime(created, time: .zero)
            CMTimebaseSetRate(created, rate: 1)
            hostView.displayLayer.controlTimebase = created
            timebase = created
        }
    }

    private func configureController() {
        if pipController != nil { return }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: hostView.displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        pipController = controller
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: 8, preferred: 6)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick() {
        enqueueCurrentFrame()
    }

    private func enqueueCurrentFrame() {
        let image = SubtitleFrameRenderer.render(
            japanese: japanese,
            chinese: chinese,
            settings: snapshot,
            size: renderSize
        )
        let pts: CMTime
        if let timebase {
            pts = CMTimebaseGetTime(timebase)
        } else {
            pts = CMTime(value: frameIndex, timescale: 30)
        }
        frameIndex += 1
        guard let buffer = SubtitleFrameRenderer.makeSampleBuffer(from: image, presentationTime: pts) else { return }
        if hostView.displayLayer.status == .failed {
            hostView.displayLayer.flush()
        }
        hostView.displayLayer.enqueue(buffer)
    }
}

extension PictureInPictureSession: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isActive = true
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isActive = false
            self.stopDisplayLink()
            self.audioKeepAlive.stop()
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in
            self.isActive = false
            self.lastError = error.localizedDescription
        }
    }
}

extension PictureInPictureSession: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        Task { @MainActor in
            let width = max(320, CGFloat(newRenderSize.width))
            let height = max(120, CGFloat(newRenderSize.height))
            self.renderSize = CGSize(width: width, height: height)
            self.enqueueCurrentFrame()
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
