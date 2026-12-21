import SwiftUI

struct CoverPosterView: View {
    let title: String
    let urlString: String?
    var width: CGFloat? = nil
    var cornerRadius: CGFloat = 6
    var badgeText: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedImage: PlatformImage?
    @State private var loadedURLString: String?

    private var displayImage: PlatformImage? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if let memoryHit = CoverImageCache.shared.memoryCachedImage(for: urlString) {
            return memoryHit
        }
        return loadedURLString == urlString ? loadedImage : nil
    }

    private var monogram: String {
        let words = title
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
        let chars = words.compactMap { $0.first }.map { String($0).uppercased() }
        return chars.isEmpty ? "G" : chars.joined()
    }

    var body: some View {
        Color.gvSecondaryBackground
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .frame(width: width)
            .overlay {
                if let image = displayImage {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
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
            .overlay(alignment: .bottomTrailing) {
                if let badgeText, !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.black.opacity(0.76), in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                        )
                        .padding(7)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.gvBorder, lineWidth: 0.5)
            )
            .task(id: urlString) {
                guard let urlString, !urlString.isEmpty else {
                    loadedImage = nil
                    loadedURLString = nil
                    return
                }
                if let memoryHit = CoverImageCache.shared.memoryCachedImage(for: urlString) {
                    loadedURLString = urlString
                    loadedImage = memoryHit
                    return
                }
                loadedImage = nil
                loadedURLString = nil
                let loaded = await CoverImageCache.shared.loadImage(from: urlString)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                    loadedURLString = urlString
                    loadedImage = loaded
                }
            }
    }
}
