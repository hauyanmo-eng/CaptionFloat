import SwiftUI

struct CaptureBandPreview: View {
    let topPercent: Double
    let bottomPercent: Double
    var mode: CaptureRegionMode = .custom

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.12, green: 0.18, blue: 0.32), Color(red: 0.05, green: 0.07, blue: 0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                Text("Netflix picture")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 14)
                    .padding(.leading, 14)

                if showsBottom || showsCustom {
                    let top = showsCustom ? topPercent : CaptionFloatConfig.bottomBandTopPercent
                    let bottom = showsCustom ? bottomPercent : 100
                    highlight
                        .frame(width: width, height: max(8, height * CGFloat((bottom - top) / 100.0)))
                        .offset(y: height * CGFloat(top / 100.0))
                    Text("日本語字幕")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: width, height: max(8, height * CGFloat((bottom - top) / 100.0)))
                        .offset(y: height * CGFloat(top / 100.0))
                }

                if showsRight {
                    let stripWidth = width * CGFloat((100 - CaptionFloatConfig.rightStripLeftPercent) / 100.0)
                    let stripTop = height * CGFloat(CaptionFloatConfig.rightStripTopPercent / 100.0)
                    let stripHeight = height * CGFloat((CaptionFloatConfig.rightStripBottomPercent - CaptionFloatConfig.rightStripTopPercent) / 100.0)
                    highlight
                        .frame(width: stripWidth, height: stripHeight)
                        .offset(x: width - stripWidth, y: stripTop)
                    HStack(alignment: .top, spacing: 4) {
                        Text("す\nね\nで\nそ\nう")
                        Text("ね\nど\nけ\nす\nん\nい\nい")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: stripWidth, height: stripHeight, alignment: .top)
                    .offset(x: width - stripWidth, y: stripTop + 6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .frame(height: 180)
        .accessibilityLabel("Subtitle capture area preview")
    }

    private var showsRight: Bool {
        mode == .auto || mode == .rightVertical
    }

    private var showsBottom: Bool {
        mode == .auto || mode == .bottomHorizontal
    }

    private var showsCustom: Bool {
        mode == .custom
    }

    private var highlight: some View {
        Rectangle()
            .fill(Color.yellow.opacity(0.28))
            .overlay(
                Rectangle()
                    .stroke(Color.yellow, lineWidth: 2)
            )
    }
}
