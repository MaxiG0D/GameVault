import CoreImage
import SwiftData
import SwiftUI

#if os(macOS)
import AppKit
private typealias GrowPlatformView = NSView
#else
import UIKit
private typealias GrowPlatformView = UIView
#endif

/// How the wide game card uses its room. A game with nothing to show is always compact.
enum DetailCardStyle: String, CaseIterable, Identifiable {
    case artwork, compact

    static let key = "details.cardStyle"

    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
}

/// The pieces of a card that travel into the detail view.
enum GrowPart: Hashable {
    case card, cover
}

extension EnvironmentValues {
    /// Set where a tapped card zooms into a pushed page.
    @Entry var gvZoomNamespace: Namespace.ID?
}

/// Where each card is on screen. It is only asked when a detail view opens or closes, so scrolling costs nothing.
@MainActor @Observable
final class GrowSources {
    /// Set while a game's cover is away being the detail view. One per game, so only that card redraws.
    @Observable
    final class Away {
        var isAway = false
    }

    @ObservationIgnored private var flags: [UUID: Away] = [:]
    /// Fades the page behind the open game: gone behind a full card, dimmed around a smaller one.
    var pageOpacity = 1.0
    /// Where the page starts on screen, below the navigation bar.
    var pageTop: CGFloat = 0

    func away(_ id: UUID) -> Away {
        if let flag = flags[id] { return flag }
        let flag = Away()
        flags[id] = flag
        return flag
    }

    func setAway(_ id: UUID?) {
        for (key, flag) in flags where flag.isAway != (key == id) {
            flag.isAway = key == id
        }
        if let id { away(id).isAway = true }
    }

    private struct Key: Hashable {
        let id: UUID
        let part: GrowPart
    }

    private struct Weak {
        weak var view: GrowPlatformView?
        var isArt = false
        var look: CoverLook?
    }

    @ObservationIgnored private var anchors: [Key: [Weak]] = [:]
    @ObservationIgnored fileprivate weak var canvas: GrowPlatformView?

    fileprivate func register(_ view: GrowPlatformView, id: UUID, part: GrowPart, isArt: Bool, look: CoverLook?) {
        let key = Key(id: id, part: part)
        var list = anchors[key, default: []].filter { $0.view != nil && $0.view !== view }
        list.append(Weak(view: view, isArt: isArt, look: look))
        anchors[key] = list
    }

    /// The part's frame in the canvas, or nil when it is scrolled away or gone.
    func frame(id: UUID, part: GrowPart) -> CGRect? {
        anchor(id: id, part: part)?.rect
    }

    /// Whether that card has its cover art behind it.
    func isArt(id: UUID, part: GrowPart) -> Bool {
        anchor(id: id, part: part)?.isArt == true
    }

    /// How that card draws its cover.
    func coverLook(id: UUID) -> CoverLook? {
        anchor(id: id, part: .cover)?.look
    }

    private func anchor(id: UUID, part: GrowPart) -> (rect: CGRect, isArt: Bool, look: CoverLook?)? {
        guard let canvas, let window = canvas.window else { return nil }
        for anchor in anchors[Key(id: id, part: part)] ?? [] {
            guard let view = anchor.view, view.window === window, !view.bounds.isEmpty else { continue }
            let rect = view.convert(view.bounds, to: canvas)
            if rect.intersects(canvas.bounds) { return (rect, anchor.isArt, anchor.look) }
        }
        return nil
    }
}

#if os(macOS)
private struct GrowAnchor: NSViewRepresentable {
    let register: (NSView) -> Void

    final class PassthroughView: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> PassthroughView { PassthroughView() }
    func updateNSView(_ view: PassthroughView, context: Context) { register(view) }
}
#else
private struct GrowAnchor: UIViewRepresentable {
    let register: (UIView) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { register(view) }
}
#endif

private struct GrowSourceModifier: ViewModifier {
    let id: UUID
    let part: GrowPart
    /// Each game has one view its page zooms out of, with these corners.
    let zoomCorner: CGFloat?
    let isArt: Bool

    @Environment(GrowSources.self) private var sources: GrowSources?
    #if os(iOS)
    @Environment(\.gvZoomNamespace) private var zoomNamespace
    #endif

    func body(content: Content) -> some View {
        // Only the cover leaves its card. The rest stays put under the growing surface.
        let isAway = part == .cover && sources?.away(id).isAway == true
        zoomSource(content)
            .backgroundPreferenceValue(CoverLookKey.self) { look in
                if let sources {
                    GrowAnchor { sources.register($0, id: id, part: part, isArt: isArt, look: look) }
                }
            }
            .opacity(isAway ? 0 : 1)
            .animation(nil, value: isAway)
    }

    /// On a narrow screen the pushed page zooms out of this view and back into it.
    @ViewBuilder
    private func zoomSource(_ content: Content) -> some View {
        #if os(iOS)
        if let zoomNamespace, let zoomCorner {
            content.matchedTransitionSource(id: id, in: zoomNamespace) {
                $0.clipShape(RoundedRectangle(cornerRadius: zoomCorner, style: .continuous))
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// How the detail view tells the overlay where the travelling pieces land.
struct GrowSlots {
    static let space = "gv.grow"

    var isFlying: Bool
    /// The sessions sit under the cover, so they wait until it has all but landed.
    var showsSessions: Bool
    /// Given by the card: a size relative to the container never settles inside a scaled view.
    var coverWidth: CGFloat
    var flyingParts: Set<GrowPart>
    var style: DetailCardStyle
    var report: (GrowPart, CGRect) -> Void
    /// How tall the card's content is, so a compact card can fit it.
    var reportHeight: (CGFloat) -> Void
}

extension View {
    func gvGrowSource(_ id: UUID, _ part: GrowPart, zoomCorner: CGFloat? = nil, isArt: Bool = false) -> some View {
        modifier(GrowSourceModifier(id: id, part: part, zoomCorner: zoomCorner, isArt: isArt))
    }

    @ViewBuilder
    func gvGrowSlot(_ slots: GrowSlots?, _ part: GrowPart) -> some View {
        if let slots {
            self
                .opacity(slots.isFlying && slots.flyingParts.contains(part) ? 0 : 1)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(GrowSlots.space))
                } action: {
                    slots.report(part, $0)
                }
        } else {
            self
        }
    }
}

private extension CGRect {
    func isClose(to other: CGRect?) -> Bool {
        guard let other else { return false }
        return abs(minX - other.minX) < 1 && abs(minY - other.minY) < 1
            && abs(width - other.width) < 1 && abs(height - other.height) < 1
    }
}

private func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

private func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
    CGRect(x: mix(a.minX, b.minX, t), y: mix(a.minY, b.minY, t), width: mix(a.width, b.width, t), height: mix(a.height, b.height, t))
}

/// 0 below `from`, 1 above `to`, eased between.
private func ramp(_ t: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
    let x = min(1, max(0, (t - from) / (to - from)))
    return x * x * (3 - 2 * x)
}

/// Runs a little ahead of `t` near 0, by `lead`, and eases into 0. Cutting `t` off there instead stops things dead.
private func settled(_ t: CGFloat, lead: CGFloat) -> CGFloat {
    let x = max(0, t)
    return (x < 2 * lead ? x * x / (4 * lead) : x - lead) / (1 - lead)
}

/// The spring is taken away just before it is at rest, and everything on screen would jump that last fraction of a
/// point after it looks landed. This is at rest, at both ends, before the spring is.
private func landed(_ progress: CGFloat) -> CGFloat {
    1 - settled(1 - settled(progress, lead: 0.01), lead: 0.01)
}

/// The card surface and everything on it, at one point of the way from the tapped card to the full view. Every
/// opacity comes from the position, so nothing runs on its own clock and closing is opening played backwards.
private struct GrowCard: ViewModifier, @MainActor Animatable {
    /// Where the surface starts.
    let surface: CGRect
    /// Where the whole view would sit for its cover to land exactly on the tapped one. It zooms from there, in step
    /// with the flying cover, so the cover never runs over the text.
    let zoom: CGRect
    let to: CGRect
    /// Whether the surface starts as a card on the page, rather than around a lone cover.
    let hasCard: Bool
    /// That card shows the cover art too, so the surface starts shaded like it.
    let fromArt: Bool
    let backdrop: CGImage?
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let progress = landed(progress)
        // Home ahead of the rest, so no wider edge hangs around the card during the spring's slow tail.
        let spread = hasCard ? settled(progress, lead: 0.1) : progress
        let rect = mix(surface, to, spread)
        // From a card, the view zooms in step with the flying cover. From a lone cover, that would hang the view off
        // the card, so it grows out of the cover's trailing edge instead. Its text then keeps exactly clear of the
        // cover, and nothing is cut off at the card's edge.
        let bud = CGRect(x: surface.maxX, y: surface.minY, width: 0, height: 0)
        let view = mix(hasCard ? zoom : bud, to, progress)
        let scale = max(view.width / max(to.width, 1), 0.01)
        let shape = RoundedRectangle(cornerRadius: mix(fromArt ? 16 : 14, 28, spread), style: .continuous)

        content
            .frame(width: to.width, height: to.height)
            .coordinateSpace(.named(GrowSlots.space))
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: view.minX - rect.minX, y: view.minY - rect.minY)
            // Over most of the way. The spring is fastest early, so a shorter fade makes the buttons blink on.
            .opacity(hasCard ? ramp(progress, 0.1, 0.92) : ramp(progress, 0.22, 0.95))
            .frame(width: max(rect.width, 0), height: max(rect.height, 0), alignment: .topLeading)
            .background { GrowBackdrop(image: backdrop, card: fromArt ? surface.size : nil, cardness: fromArt ? 1 - min(1, spread) : 0) }
            .clipShape(shape)
            // Clipping hides what runs past the card but leaves it tappable.
            .contentShape(shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.11), lineWidth: 1) }
            // Gone before the spring's last few points, so nothing lingers around the landed cover.
            .opacity(hasCard ? ramp(progress, 0, 0.3) : ramp(progress, 0.04, 0.45))
            .offset(x: rect.minX, y: rect.minY)
    }
}

/// Fills whatever size the card is at that moment. The blur is baked into the image, so it costs nothing to resize.
private struct GrowBackdrop: View {
    let image: CGImage?
    /// The size of the Now Playing card (`PlayingView`'s hero) when opening from it.
    let card: CGSize?
    /// 1 shades the art like that card, 0 like the open game.
    let cardness: CGFloat

    var body: some View {
        Color.gvCardBackground
            .overlay {
                if let image {
                    GeometryReader { proxy in
                        let frame = frame(of: image, in: proxy.size)
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                    }
                    .saturation(mix(1, 1.35, cardness))
                }
            }
            .overlay {
                if image != nil {
                    ZStack {
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.42), location: 0),
                                .init(color: .black.opacity(0.55), location: 0.34),
                                .init(color: Color.gvCardBackground, location: 0.72)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .opacity(1 - cardness)
                        if cardness > 0 {
                            let scrim = Color(red: 0.05, green: 0.05, blue: 0.07)
                            LinearGradient(colors: [scrim.opacity(0.26), scrim.opacity(0.64)], startPoint: .top, endPoint: .bottom)
                                .opacity(cardness)
                        }
                    }
                }
            }
            .clipped()
    }

    /// Framed as on the Now Playing card at every size: 8 points past each side, hung from the top edge. The art only
    /// grows with the surface, so it never slides underneath it.
    private func frame(of image: CGImage, in size: CGSize) -> CGRect {
        let aspect = CGFloat(max(image.height, 1)) / CGFloat(max(image.width, 1))
        func width(filling box: CGSize) -> CGFloat { max(box.width + 16, (box.height + 16) / aspect) }
        // How far the card raises its art, for each point of the art's width. Without a card, a typical one.
        let raise = card.map { (8 + $0.height * 0.08) / width(filling: $0) } ?? 0.03
        // Never so narrow that raising it uncovers the bottom.
        let fitted = max(width(filling: size), size.height / max(aspect - raise, 0.1))
        return CGRect(x: (size.width - fitted) / 2, y: -raise * fitted, width: fitted, height: fitted * aspect)
    }
}

/// A blurred copy of a cover, small enough to make in a few milliseconds, off the main thread.
private enum GrowBlur {
    nonisolated(unsafe) private static let cache = NSCache<NSString, CGImage>()
    /// Its first blur costs far more than the rest, so there is a single one, used once before the first opening.
    private static let context = CIContext()

    private static let width: CGFloat = 400

    static func cached(_ key: String) -> CGImage? { cache.object(forKey: key as NSString) }

    static func warmUp() {
        Task.detached(priority: .utility) {
            let blank = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: width, height: width * 4 / 3))
            _ = blur(blank)
        }
    }

    static func make(_ source: CGImage, key: String) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            let input = CIImage(cgImage: source)
            guard let result = blur(input) else { return nil }
            cache.setObject(result, forKey: key as NSString)
            return result
        }.value
    }

    private static func blur(_ input: CIImage) -> CGImage? {
        let scale = min(1, width / input.extent.width)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        // 0.75% of the width, the same softness as the Playing card.
        let output = small.clampedToExtent()
            .applyingGaussianBlur(sigma: small.extent.width * 0.0075)
            .cropped(to: small.extent)
        return context.createCGImage(output, from: small.extent)
    }
}

/// The cover on its way between its card and the detail view.
private struct GrowCover: View, @MainActor Animatable {
    let title: String
    let urlString: String?
    let badge: String?
    let from: CGRect
    let to: CGRect
    /// The covers it leaves and lands on. It turns from one into the other, so neither handover shows.
    let fromLook: CoverLook
    let toLook: CoverLook
    /// Where the page dissolves behind the iPad's tab bar. Empty where it doesn't.
    let tabBarFade: CGRect
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let progress = landed(progress)
        let rect = mix(from, to, progress)
        let look = fromLook.mixed(with: toLook, by: progress)

        CoverPosterView(title: title, urlString: urlString, width: max(rect.width, 1), badgeText: badge, flyingLook: look)
            .frame(width: max(rect.width, 1), height: max(rect.height, 1))
            .modifier(FlyingTabBarFade(area: tabBarFade.offsetBy(dx: 0, dy: -rect.minY), size: rect.size, strength: 1 - progress))
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
    }
}

/// Gives the cover the page's own fade as it leaves or lands, so a card half under the tab bar takes it back without a jump.
private struct FlyingTabBarFade: ViewModifier {
    let area: CGRect
    let size: CGSize
    let strength: CGFloat

    /// Room for the shadow, which the mask would cut off.
    private static let margin: CGFloat = 60

    func body(content: Content) -> some View {
        #if os(iOS)
        if area.isEmpty {
            content
        } else {
            content.mask(alignment: .topLeading) {
                VStack(spacing: 0) {
                    TopTabBar.fade(strength: strength)
                        .frame(height: area.height)
                    Color.black
                        .frame(height: max(0, size.height - area.maxY) + Self.margin)
                }
                .frame(width: size.width + Self.margin * 2)
                .offset(x: -Self.margin, y: area.minY)
            }
        }
        #else
        content
        #endif
    }
}

/// The open game, grown out of its card to fill the canvas inside the safe area.
struct GrowDetailOverlay: View {
    let gameID: UUID?
    let allGames: [GameEntry]
    let sources: GrowSources
    let onClose: () -> Void

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var shownID: UUID?
    @State private var origin: [GrowPart: CGRect] = [:]
    @State private var coverLook: CoverLook?
    /// Where the cover lands, measured inside the card.
    @State private var coverSlot: CGRect?
    @State private var canvasSize: CGSize = .zero
    /// The Duo has a strip of buttons down the trailing side, which already leaves a margin there.
    @State private var hasSideStrip = false
    @State private var canvasTop: CGFloat = 0
    @State private var progress: CGFloat = 0
    @State private var isFlying = false
    @State private var hasStarted = false
    /// The card's own cover is hidden. Until then the flying one would double its shadow.
    @State private var hasLeft = false
    @State private var generation = 0
    @State private var backdrop: CGImage?
    @State private var backdropTask: Task<Void, Never>?
    @State private var fromArt = false
    /// Art is on its way or already here. Known from the first frame, so the card never turns dark halfway open.
    @State private var isArtCard = false
    /// A new detail view for every opening, so it always reports where its cover lands.
    @State private var opening = 0
    @State private var showsSessions = false
    @AppStorage(DetailCardStyle.key) private var preferredStyle = DetailCardStyle.artwork
    /// Settled at opening, so the card never changes shape under the reader.
    @State private var style = DetailCardStyle.artwork
    @State private var contentHeight: CGFloat?
    /// Where a compact card was centred as it opened. It grows downward from there, so what was clicked stays put.
    @State private var openingTop: CGFloat?

    /// 15% quicker than the mockup Max first saw.
    private static let spring = Animation.spring(response: 0.45, dampingFraction: 0.88)

    private var shownGame: GameEntry? {
        allGames.first { $0.id == shownID }
    }

    /// The iPad's tab bar floats over the canvas, so the card starts below it.
    private var barHeight: CGFloat {
        #if os(iOS)
        hasSideStrip ? 0 : max(0, sources.pageTop - canvasTop)
        #else
        0
        #endif
    }

    private var tabBarFade: CGRect {
        #if os(iOS)
        guard TopTabBar.isShown(.regular) else { return .zero }
        return CGRect(x: 0, y: -canvasTop, width: canvasSize.width, height: max(0, sources.pageTop))
        #else
        .zero
        #endif
    }

    private var cardRect: CGRect {
        // With the strip, the card runs to the edge of the canvas and covers the toolbar all the way.
        let available = canvasSize.width - (hasSideStrip ? 9 : 24)
        let width = max(0, min(available, style == .compact ? 900 : 1100))
        let top = 12 + barHeight
        let room = max(0, canvasSize.height - top - 12)
        let height = style == .compact ? min(room, contentHeight ?? room) : room
        let y = min(openingTop ?? top + (room - height) / 2, top + room - height)
        return CGRect(x: 12 + (available - width) / 2, y: max(top, y), width: width, height: height)
    }

    private var zoomRect: CGRect {
        let card = cardRect
        if let cover = origin[.cover], let slot = coverSlot, slot.width > 0 {
            let scale = cover.width / slot.width
            return CGRect(
                x: cover.minX - slot.minX * scale,
                y: cover.minY - slot.minY * scale,
                width: card.width * scale,
                height: card.height * scale
            )
        }
        return origin[.card] ?? card.insetBy(dx: card.width * 0.04, dy: card.height * 0.04)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .background { GrowAnchor { sources.canvas = $0 } }
                .allowsHitTesting(false)

            if let game = shownGame, canvasSize != .zero {
                // The page itself fades out (see the browser), this only catches taps around the card.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onClose)
                    // Leaves the toolbar its own taps.
                    .padding(.top, barHeight)
                    .allowsHitTesting(gameID != nil)

                card(for: game)

                if isFlying, hasLeft, let from = origin[.cover], let slot = coverSlot {
                    GrowCover(
                        title: game.title,
                        urlString: game.coverURLString,
                        badge: game.releaseCountdownLabel,
                        from: from,
                        to: slot.offsetBy(dx: cardRect.minX, dy: cardRect.minY),
                        fromLook: coverLook ?? CoverLook(.none, cornerRadius: 7, isDark: colorScheme == .dark),
                        toLook: CoverLook(.hero, cornerRadius: 16, isDark: isArtCard || colorScheme == .dark),
                        tabBarFade: tabBarFade,
                        progress: progress
                    )
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { canvasSize = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { canvasTop = $0 }
        .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.trailing > 40 } action: { hasSideStrip = $0 }
        .onChange(of: gameID, initial: true) { _, id in
            if let id {
                prepare(id)
            } else {
                close()
            }
        }
        // Rotating or resizing centres it afresh.
        .onChange(of: canvasSize.width) { _, _ in openingTop = nil }
        .onChange(of: allGames.count) { _, _ in
            if shownID != nil, shownGame == nil { finish() }
        }
        .task { GrowBlur.warmUp() }
        .onDisappear {
            sources.setAway(nil)
            sources.pageOpacity = 1
        }
    }

    private func card(for game: GameEntry) -> some View {
        GameDetailView(
            game: game,
            isExpandedLayout: true,
            onDeleteDismiss: onClose,
            onCloseInspector: onClose,
            grow: GrowSlots(isFlying: isFlying && origin[.cover] != nil, showsSessions: showsSessions, coverWidth: min(320, max(180, cardRect.width * (style == .compact ? 0.34 : 0.3))), flyingParts: [.cover], style: style, report: { part, rect in
                // Measured under a moving transform, so it jitters by fractions of a point. Following that would
                // move the transform, which moves the measurement, forever.
                guard part == .cover, !rect.isClose(to: coverSlot) else { return }
                coverSlot = rect
                startFlight()
            }, reportHeight: { height in
                guard abs(height - (contentHeight ?? 0)) > 1 else { return }
                // Once open, the card eases to its new height, as when About is expanded.
                withAnimation(hasStarted && !isFlying && !reduceMotion ? Motion.snappy : nil) { contentHeight = height.rounded(.up) }
            })
        )
        .id(opening)
        .modifier(
            GrowCard(
                surface: origin[.card] ?? origin[.cover] ?? zoomRect,
                zoom: zoomRect,
                to: cardRect,
                hasCard: origin[.card] != nil,
                fromArt: fromArt,
                backdrop: backdrop,
                progress: progress
            )
        )
        // With cover art behind it, the card is a dark surface in both appearances, like the Now Playing card.
        .environment(\.colorScheme, isArtCard ? .dark : colorScheme)
        .allowsHitTesting(gameID != nil)
    }

    private func measure(_ id: UUID) -> [GrowPart: CGRect] {
        guard !reduceMotion else { return [:] }
        var frames: [GrowPart: CGRect] = [:]
        for part in [GrowPart.card, .cover] {
            frames[part] = sources.frame(id: id, part: part)
        }
        return frames
    }

    private func prepare(_ id: UUID) {
        generation += 1
        opening += 1
        sources.setAway(nil)
        origin = measure(id)
        coverLook = sources.coverLook(id: id)
        fromArt = sources.isArt(id: id, part: .card)
        coverSlot = nil
        contentHeight = nil
        openingTop = nil
        let game = allGames.first { $0.id == id }
        style = preferredStyle == .artwork && !TrailerStore.shared.media(for: game?.igdbId).isEmpty ? .artwork : .compact
        progress = 0
        isFlying = true
        hasStarted = false
        hasLeft = false
        showsSessions = false
        backdrop = nil
        backdropTask = nil
        isArtCard = false
        shownID = id
        loadBackdrop(id)
    }

    private func loadBackdrop(_ id: UUID) {
        guard coordinator.coverBackdropStyle != .off,
              let urlString = allGames.first(where: { $0.id == id })?.coverURLString, !urlString.isEmpty
        else { return }
        if let ready = GrowBlur.cached(urlString) {
            backdrop = ready
            isArtCard = true
            return
        }
        guard let image = CoverImageCache.shared.cachedImage(for: urlString) else { return }
        #if os(macOS)
        let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        let source = image.cgImage
        #endif
        // Ready within a frame or two. The flight waits for it, or the card would set off as a plain dark slab.
        guard let source else { return }
        isArtCard = true
        let current = generation
        backdropTask = Task {
            let result = await GrowBlur.make(source, key: urlString)
            guard current == generation else { return }
            backdrop = result
        }
    }

    /// Runs once the detail view has said where the cover lands.
    private func startFlight() {
        guard !hasStarted, gameID != nil else { return }
        hasStarted = true
        let current = generation
        Task { @MainActor in
            await backdropTask?.value
            guard current == generation, let id = shownID else { return }
            // Same frame as the flying cover takes its place.
            if origin[.cover] != nil { sources.setAway(id) }
            hasLeft = true
            openingTop = style == .compact ? cardRect.minY : nil
            withAnimation(reduceMotion ? Motion.fade : Self.spring, completionCriteria: .removed) {
                progress = 1
                sources.pageOpacity = style == .compact ? 0.3 : 0
            } completion: {
                if current == generation { isFlying = false }
            }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 200))
            guard current == generation else { return }
            withAnimation(.easeOut(duration: 0.2)) { showsSessions = true }
        }
    }

    private func close() {
        guard let id = shownID else { return }
        generation += 1
        let current = generation
        guard shownGame != nil else { return finish() }

        origin = measure(id)
        coverLook = sources.coverLook(id: id)
        fromArt = sources.isArt(id: id, part: .card)
        isFlying = true
        sources.setAway(origin[.cover] != nil ? id : nil)
        hasLeft = true
        withAnimation(.easeOut(duration: 0.1)) { showsSessions = false }
        withAnimation(reduceMotion ? Motion.fade : Self.spring, completionCriteria: .removed) {
            progress = 0
            sources.pageOpacity = 1
        } completion: {
            if current == generation { finish() }
        }
    }

    private func finish() {
        // The card's own cover returns in the same frame the flying one leaves, in the same place.
        sources.setAway(nil)
        sources.pageOpacity = 1
        shownID = nil
        backdrop = nil
        isArtCard = false
    }
}
