import SwiftUI

struct CoverPosterView: View {
    let title: String
    let urlString: String?
    var width: CGFloat? = nil
    var cornerRadius: CGFloat = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: PlatformImage?

    private var monogram: String {
        let words = title
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
        let chars = words.compactMap { $0.first }.map { String($0).uppercased() }
        return chars.isEmpty ? "G" : chars.joined()
    }

    var body: some View {
        ZStack {
            Color.gvSecondaryBackground

            if let image {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: width.map { max(11, min(22, $0 * 0.28)) } ?? 16, weight: .regular))
                        .foregroundStyle(.secondary)
                    if (width ?? 60) >= 48 {
                        Text(monogram)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(4)
            }
        }
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .frame(width: width)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.gvBorder, lineWidth: 0.5)
        )
        .task(id: urlString) {
            if let cached = CoverImageCache.shared.cachedImage(for: urlString) {
                image = cached
                return
            }
            image = nil
            guard let urlString, !urlString.isEmpty else { return }
            let loaded = await CoverImageCache.shared.loadImage(from: urlString)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                image = loaded
            }
        }
    }
}
