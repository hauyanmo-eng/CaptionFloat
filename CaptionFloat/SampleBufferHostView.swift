import AVFoundation
import SwiftUI
import UIKit

final class SampleBufferHostUIView: UIView {
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
        layer.addSublayer(displayLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        displayLayer.frame = bounds
    }
}

struct SampleBufferPreview: UIViewRepresentable {
    let hostView: SampleBufferHostUIView

    func makeUIView(context: Context) -> SampleBufferHostUIView {
        hostView
    }

    func updateUIView(_ uiView: SampleBufferHostUIView, context: Context) {}
}
