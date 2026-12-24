import SwiftUI

/// The pictures on the wide card: one large under the text, up to two under the sessions.
struct DetailMedia {
    enum Item: Hashable {
        case trailer(GameTrailer)
        case screenshot(String)
    }

    private(set) var large: Item?
    private(set) var small: [Item]

    /// A trailer leads; screenshots fill the small places first, other trailers what is left.
    init(trailers: [GameTrailer], screenshots: [String]) {
        var shots = screenshots.map(Item.screenshot)
        if let first = trailers.first {
            large = .trailer(first)
        } else {
            large = shots.isEmpty ? nil : shots.removeFirst()
        }
        small = Array((shots + trailers.dropFirst().map(Item.trailer)).prefix(2))
    }

    @MainActor init(igdbID: Int?) {
        let media = TrailerStore.shared.media(for: igdbID)
        self.init(trailers: media.trailers, screenshots: media.screenshots)
    }

    @MainActor init(game: GameEntry) {
        self.init(igdbID: game.igdbId)
    }

    mutating func keep(_ isKept: (Item) -> Bool) {
        small.removeAll { !isKept($0) }
        if let first = large, !isKept(first) { large = small.isEmpty ? nil : small.removeFirst() }
    }

    static func urls(for item: Item) -> [String] {
        switch item {
        case .trailer(let trailer):
            trailer.thumbnailURLStrings
        case .screenshot(let id):
            // Never "screenshot_big": it cuts the edges off, so the picture would jump to its full screen version.
            ["https://images.igdb.com/igdb/image/upload/t_720p/\(id).jpg"]
        }
    }
}

/// Opens full screen: a trailer in the player, a screenshot in the viewer.
struct DetailMediaTile: View {
    static let cornerRadius: CGFloat = 14

    let item: DetailMedia.Item
    let isLarge: Bool
    /// Width over height. Nil keeps the shape of the game card.
    var ratio: CGFloat?
    let image: PlatformImage?
    /// Everything the game has, so the tapped one can open with the rest after it.
    let all: GameMedia

    /// Holds the tile's place without redrawing it on every scroll.
    private final class Place {
        var frame = CGRect.zero
        /// What the scroll view shows of it.
        var visible = CGRect.zero
    }

    @Environment(AppCoordinator.self) private var coordinator
    @State private var place = Place()

    var body: some View {
        Button(action: open) {
            picture
        }
        .buttonStyle(TactileButtonStyle())
        .onGeometryChange(for: [CGRect].self) { proxy in
            let frame = proxy.frame(in: .global)
            guard let bounds = proxy.bounds(of: .scrollView) else { return [frame, frame] }
            return [frame, frame.intersection(bounds.offsetBy(dx: frame.minX, dy: frame.minY))]
        } action: {
            place.frame = $0[0]
            place.visible = $0[1]
        }
        .opacity(isAway ? 0 : 1)
        .accessibilityLabel(label)
    }

    private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        return Color.primary.opacity(0.06)
            .aspectRatio(ratio ?? (isLarge ? 16 / 9 : 2.2), contentMode: .fit)
            .overlay {
                if let image {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.11), lineWidth: 1) }
            .overlay {
                if case .trailer = item {
                    Image(systemName: "play.fill")
                        .font(.system(size: isLarge ? 20 : 13))
                        .foregroundStyle(.white)
                        .frame(width: isLarge ? 58 : 36, height: isLarge ? 58 : 36)
                        .background(.black.opacity(0.55), in: Circle())
                }
            }
            .contentShape(shape)
    }

    private var isAway: Bool {
        if case .screenshot(let id) = item { coordinator.flyingScreenshot == id } else { false }
    }

    private var label: String {
        switch item {
        case .trailer(let trailer): "Play \(TrailerStore.shared.title(for: trailer))"
        case .screenshot: "Open Screenshot"
        }
    }

    private func open() {
        guard !coordinator.isShowingMedia else { return }
        switch item {
        case .trailer(let trailer):
            coordinator.playingTrailers = [trailer] + all.trailers.filter { $0 != trailer }
        case .screenshot(let id):
            coordinator.openScreenshots = OpenScreenshots(
                ids: all.screenshots.contains(id) ? all.screenshots : [id], start: id, image: image,
                frame: place.frame, visible: place.visible
            )
        }
    }
}

extension DetailMedia {
    var items: [Item] { (large.map { [$0] } ?? []) + small }

    /// Fetches the pictures of games not opened yet, so their cards open with them already there.
    @MainActor static func prefetch(igdbIDs: [Int]) async {
        for id in igdbIDs {
            let found = TrailerStore.shared.media(for: id)
            let media = DetailMedia(trailers: found.trailers, screenshots: found.screenshots)
            for item in media.items {
                for url in urls(for: item) {
                    if Task.isCancelled { return }
                    if await CoverImageCache.shared.download(url) { break }
                }
            }
        }
    }

    /// What is already on hand, but only when that is every picture, so they never show one at a time.
    var cachedImages: [Item: PlatformImage] {
        var images: [Item: PlatformImage] = [:]
        for item in items {
            images[item] = Self.urls(for: item)
                .lazy.compactMap { CoverImageCache.shared.cachedImage(for: $0) }.first
        }
        return images.count == items.count ? images : [:]
    }

    /// All the pictures together, so they arrive as one.
    func loadImages() async -> [Item: PlatformImage] {
        await withTaskGroup(of: (Item, PlatformImage?).self) { group in
            for item in items {
                group.addTask {
                    for url in Self.urls(for: item) {
                        if let image = await CoverImageCache.shared.loadImage(from: url) { return (item, image) }
                    }
                    return (item, nil)
                }
            }
            var images: [Item: PlatformImage] = [:]
            for await (item, image) in group { images[item] = image }
            return images
        }
    }
}
