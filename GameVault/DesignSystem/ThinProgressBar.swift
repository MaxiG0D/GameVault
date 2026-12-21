import SwiftUI

struct ThinProgressBar: View {
    let fraction: Double
    var height: CGFloat = 2.5

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clamped: Double {
        min(1.0, max(0.0, fraction))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.gvTrack)
                Capsule()
                    .fill(Color.primary)
                    .frame(width: proxy.size.width * clamped)
                    .animation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion), value: clamped)
            }
        }
        .frame(height: height)
        .accessibilityValue("\(Int((clamped * 100).rounded())) percent")
    }
}
