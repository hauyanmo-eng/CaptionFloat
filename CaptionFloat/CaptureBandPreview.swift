import SwiftUI

struct CaptureBandPreview: View {
    let topPercent: Double
    let bottomPercent: Double

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let top = height * CGFloat(topPercent / 100.0)
            let bandHeight = max(8, height * CGFloat((bottomPercent - topPercent) / 100.0))

            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.12, green: 0.18, blue: 0.32), Color(red: 0.05, green: 0.07, blue: 0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                VStack(spacing: 8) {
                    Text("Netflix picture")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text("日本語字幕")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.bottom, 18)
                }
                .padding(.top, 16)

                Rectangle()
                    .fill(Color.yellow.opacity(0.28))
                    .overlay(
                        Rectangle()
                            .stroke(Color.yellow, lineWidth: 2)
                    )
                    .frame(height: bandHeight)
                    .offset(y: top)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .frame(height: 180)
        .accessibilityLabel("Subtitle capture band preview")
    }
}
