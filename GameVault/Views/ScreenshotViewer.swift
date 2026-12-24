import SwiftUI

/// The screenshots on screen, and where the tapped one came from.
struct OpenScreenshots {
    /// IGDB image ids, all the game has.
    let ids: [String]
    let start: String
    /// What its tile shows, so it can fly before the sharp one is here.
    let image: PlatformImage?
    /// The tile, in global coordinates.
    let frame: CGRect
    /// The part of it on screen. A page can cut the tile off at its edge.
    let visible: CGRect

    /// How much of the tile is cut off on each side.
    var cut: EdgeInsets {
        guard !visible.isNull, !visible.isEmpty else { return EdgeInsets() }
        return EdgeInsets(
            top: max(0, visible.minY - frame.minY), leading: max(0, visible.minX - frame.minX),
            bottom: max(0, frame.maxY - visible.maxY), trailing: max(0, frame.maxX - visible.maxX)
        )
    }
}

/// Shows the trailer player and the screenshot viewer over everything in its window.
/// A sheet needs its own, because nothing presented from behind it can cover it.
struct MediaCover: ViewModifier {
    let isActive: Bool

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        #if os(macOS)
        content.overlay {
            if isActive { media }
        }
        #else
        content
            .fullScreenCover(isPresented: Binding(
                get: { isActive && coordinator.isShowingMedia },
                set: { if !$0 { close() } }
            )) {
                media.presentationBackground(.clear)
            }
            // They fade themselves in and out.
            .transaction(value: coordinator.isShowingMedia) { $0.disablesAnimations = true }
        #endif
    }

    @ViewBuilder
    private var media: some View {
        if let screenshots = coordinator.openScreenshots {
            ScreenshotViewer(screenshots: screenshots, pageColorScheme: colorScheme, onClosed: close)
        } else {
            TrailerPlayerView(trailers: coordinator.playingTrailers, pageColorScheme: colorScheme, onClosed: close)
        }
    }

    private func close() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            coordinator.playingTrailers = []
            coordinator.openScreenshots = nil
            coordinator.flyingScreenshot = nil
        }
    }
}

/// A game's screenshots on black, one per page. The tapped one grows out of its tile and shrinks back into it.
struct ScreenshotViewer: View {
    let screenshots: OpenScreenshots
    let pageColorScheme: ColorScheme
    let onClosed: () -> Void

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: String?
    /// Black behind, and the picture at full size.
    @State private var isShown = false
    /// The picture is on its way, drawn on its own over the hidden pages.
    @State private var isFlying: Bool
    /// What flies: the sharp picture when it is on hand, or the one from the tile.
    @State private var flown: PlatformImage?
    @State private var showsPages = false
    @State private var isClosing = false
    @State private var isZoomed = false
    @State private var isDark = false
    #if os(iOS)
    @State private var closeOpacity: CGFloat = 0
    /// Kept, because the system crossfades to every new one, which dims the button.
    @State private var closeImage = Self.closeImage(opacity: 0)
    #endif
    @State private var drag: CGFloat = 0
    /// The stage's corner in the window. Nil until it is really there, so nothing flies from a wrong place.
    @State private var origin: CGPoint?
    @State private var spot = WindowSpot()
    /// The window when the picture left its tile. In another shape, the tile is somewhere else.
    @State private var windowSize: CGSize?

    // Curves that end exactly on their target. A spring counts as complete a few points short, and the picture would jump there.
    private static let openCurve = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.46)
    private static let closeCurve = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.42)

    init(screenshots: OpenScreenshots, pageColorScheme: ColorScheme, onClosed: @escaping () -> Void) {
        self.screenshots = screenshots
        self.pageColorScheme = pageColorScheme
        self.onClosed = onClosed
        _selection = State(initialValue: screenshots.start)
        _isFlying = State(initialValue: screenshots.image != nil)
        _flown = State(initialValue: ScreenshotPage.sharpImage(screenshots.start) ?? screenshots.image)
    }

    var body: some View {
        content
            .task { await open() }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .background(.white.opacity(0.14), in: Circle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close Screenshots")
            }
            .padding(.horizontal, 12)
            .frame(height: 52)
            .opacity(isShown ? 1 : 0)
            // The picture passes over the button, not under it.
            .zIndex(-1)

            stage
                .padding(.bottom, 20)
        }
        .background { black }
        .ignoresSafeArea()
        .background { TitlebarFade(isHidden: isShown, duration: reduceMotion ? 0.18 : 0.32) }
        #else
        NavigationStack {
            GeometryReader { proxy in
                // Upright, the picture has room across the whole screen. Sideways it would run under the Duo's side bar.
                // Never the bar on top: it grows with the close button, which would move the picture mid-flight.
                stage.ignoresSafeArea(.container, edges: proxy.size.height > proxy.size.width ? .all : .vertical)
            }
                .background { black.ignoresSafeArea() }
                .containerBackground(.clear, for: .navigation)
                .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .toolbar {
                    // An image and nothing else, or the Duo moves it out of its side bar. Drawn at each opacity,
                    // because the system ignores a fade here: the button would blink in and out.
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: close) {
                            Image(uiImage: closeImage)
                                .renderingMode(.original)
                        }
                        .accessibilityLabel("Close Screenshots")
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
        }
        .preferredColorScheme(isDark ? .dark : pageColorScheme)
        #endif
    }

    private var black: some View {
        Color.black.opacity(isShown ? 1 - min(0.6, abs(drag) / 500) : 0)
    }

    private var stage: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                pages(proxy.size)
                    .offset(y: drag)
                    .opacity(showsPages && isShown ? 1 : 0)

                if isFlying, let origin, let flown {
                    flyer(flown, from: origin, in: proxy.size)
                        .transition(.opacity)
                        // On its way out it would otherwise drop behind the pages.
                        .zIndex(1)
                }
            }
            .background { WindowSpotReader(spot: spot) }
        }
        .environment(\.colorScheme, .dark)
        #if os(macOS)
        .overlay { arrows }
        #endif
    }

    private func pages(_ size: CGSize) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(screenshots.ids, id: \.self) { id in
                    ScreenshotPage(
                        id: id,
                        placeholder: id == screenshots.start ? screenshots.image : nil,
                        isZoomed: $isZoomed,
                        onPull: onPull
                    )
                    .frame(width: size.width, height: size.height)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $selection)
        .scrollIndicators(.hidden)
        // The system draws a grey band and a line under a top button that has no glass.
        .scrollEdgeEffectHidden(true, for: .all)
        .scrollDisabled(isZoomed)
        .frame(width: size.width, height: size.height)
        // A scroll view draws under a side bar, where the next picture would show.
        .clipped()
    }

    private func flyer(_ image: PlatformImage, from origin: CGPoint, in size: CGSize) -> some View {
        let tile = screenshots.frame.offsetBy(dx: -origin.x, dy: -origin.y)
        let full = Self.fit(image.size, in: size).offsetBy(dx: 0, dy: drag)
        let rect = isShown ? full : tile
        let shape = RoundedRectangle(cornerRadius: isShown ? 0 : DetailMediaTile.cornerRadius, style: .continuous)
        return Image(platformImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: rect.width, height: rect.height)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.white.opacity(isShown ? 0 : 0.11), lineWidth: 1) }
            // Only what the page shows leaves the tile, or the rest would appear and vanish in one frame.
            .clipShape(CutRectangle(cut: isShown ? EdgeInsets() : screenshots.cut))
            .position(x: rect.midX, y: rect.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var onPull: (ImagePull) -> Void {
        #if os(iOS)
        { pull($0) }
        #else
        { _ in }
        #endif
    }

    static func fit(_ image: CGSize, in size: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0 else { return CGRect(origin: .zero, size: size) }
        let scale = min(size.width / image.width, size.height / image.height)
        let fitted = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(
            x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
            width: fitted.width, height: fitted.height
        )
    }

    #if os(iOS)
    private static func closeImage(opacity: CGFloat) -> UIImage {
        let size = CGSize(width: 44, height: 44)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor(white: 0.17, alpha: opacity).setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
            let cross = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            guard let cross else { return }
            cross.draw(
                at: CGPoint(x: (size.width - cross.size.width) / 2, y: (size.height - cross.size.height) / 2),
                blendMode: .normal, alpha: opacity
            )
        }
    }

    private func fadeClose(to target: CGFloat, duration: Double) async {
        let start = closeOpacity
        let began = ContinuousClock.now
        while closeOpacity != target {
            // Closing takes over from a fade in that is still running.
            guard isClosing == (target == 0) else { return }
            let progress = min(1, (ContinuousClock.now - began) / .seconds(duration))
            closeOpacity = start + (target - start) * progress
            closeImage = Self.closeImage(opacity: closeOpacity)
            try? await Task.sleep(for: .milliseconds(8))
        }
    }

    /// Pulled down, the picture follows the finger and closes when let go far enough.
    private func pull(_ pull: ImagePull) {
        guard !isClosing else { return }
        switch pull {
        case .moved(let distance):
            drag = max(0, distance)
        case .ended(let distance, let speed):
            if distance > 90 || (distance > 20 && speed > 700) {
                close()
            } else {
                withAnimation(Motion.panel) { drag = 0 }
            }
        }
    }
    #else
    private var arrows: some View {
        HStack {
            arrow("Previous", systemImage: "chevron.left", key: .leftArrow, by: -1)
            Spacer()
            arrow("Next", systemImage: "chevron.right", key: .rightArrow, by: 1)
        }
        .padding(.horizontal, 12)
        .opacity(isShown && !isFlying ? 1 : 0)
        .animation(Motion.fade, value: isFlying)
    }

    private func neighbor(_ step: Int) -> String? {
        let index = (screenshots.ids.firstIndex(of: selection ?? "") ?? 0) + step
        return screenshots.ids.indices.contains(index) ? screenshots.ids[index] : nil
    }

    @ViewBuilder
    private func arrow(_ title: LocalizedStringKey, systemImage: String, key: KeyEquivalent, by step: Int) -> some View {
        let exists = neighbor(step) != nil
        Button {
            // Looked up at the press: a keyboard shortcut keeps the action it was first given.
            guard let id = neighbor(step) else { return }
            withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) { selection = id }
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.5), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: [])
        .disabled(!exists)
        .opacity(exists ? 1 : 0)
        .accessibilityLabel(title)
    }
    #endif

    private func open() async {
        guard !isShown, !isClosing else { return }
        // iOS lays the cover out below the screen before putting it in place.
        for _ in 0..<30 where spot.origin == nil {
            try? await Task.sleep(for: .milliseconds(8))
        }
        guard !isClosing else { return }
        origin = spot.origin
        windowSize = spot.windowSize
        if origin == nil { isFlying = false }
        if !isFlying || reduceMotion { showsPages = true }
        // The flight starts with a frame that has the picture on its tile.
        try? await Task.sleep(for: .milliseconds(16))
        guard !isClosing else { return }
        coordinator.flyingScreenshot = isFlying && !reduceMotion ? screenshots.start : nil
        if reduceMotion { isFlying = false }
        withAnimation(reduceMotion ? Motion.fade : Self.openCurve, completionCriteria: .logicallyComplete) {
            isShown = true
        } completion: {
            guard !isClosing else { return }
            // The flown picture fades off the sharp one under it.
            showsPages = true
            withAnimation(.easeOut(duration: 0.2)) { isFlying = false }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(110))
            if !isClosing { isDark = true }
            #if os(iOS)
            await fadeClose(to: 1, duration: 0.2)
            #endif
        }
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        isDark = false
        #if os(iOS)
        Task { await fadeClose(to: 0, duration: 0.12) }
        #endif
        // Only the tapped one has a tile to go back to; the others fade.
        let fliesBack = selection == screenshots.start && windowSize == spot.windowSize && spot.origin != nil && screenshots.image != nil && !isZoomed && !reduceMotion
        if fliesBack {
            origin = spot.origin ?? origin
            flown = ScreenshotPage.sharpImage(screenshots.start) ?? flown
            isFlying = true
            showsPages = false
        } else {
            coordinator.flyingScreenshot = nil
        }
        // Next tick, so the picture is drawn at full size before it leaves.
        Task { @MainActor in
            withAnimation(fliesBack ? Self.closeCurve : Motion.fade, completionCriteria: .logicallyComplete) {
                isShown = false
                if fliesBack { drag = 0 }
            } completion: {
                coordinator.flyingScreenshot = nil
                onClosed()
            }
        }
    }
}

private struct CutRectangle: Shape {
    var cut: EdgeInsets

    var animatableData: EdgeInsets.AnimatableData {
        get { cut.animatableData }
        set { cut.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(CGRect(
            x: rect.minX + cut.leading, y: rect.minY + cut.top,
            width: max(0, rect.width - cut.leading - cut.trailing), height: max(0, rect.height - cut.top - cut.bottom)
        ))
    }
}

/// Where a view really is in its window, asked of the platform when needed.
@MainActor
private final class WindowSpot {
    #if os(macOS)
    weak var view: NSView?
    #else
    weak var view: UIView?
    #endif

    var windowSize: CGSize? { view?.window?.frame.size }

    /// From the window's top left, as SwiftUI's global space counts.
    var origin: CGPoint? {
        guard let view, let window = view.window, view.bounds.width > 0 else { return nil }
        #if os(macOS)
        guard let content = window.contentView else { return nil }
        let frame = view.convert(view.bounds, to: content)
        return CGPoint(x: frame.minX, y: content.isFlipped ? frame.minY : content.bounds.height - frame.maxY)
        #else
        let frame = view.convert(view.bounds, to: nil)
        return window.bounds.intersects(frame) ? frame.origin : nil
        #endif
    }
}

#if os(macOS)
private struct WindowSpotReader: NSViewRepresentable {
    let spot: WindowSpot
    func makeNSView(context: Context) -> NSView { let view = NSView(); spot.view = view; return view }
    func updateNSView(_ view: NSView, context: Context) {}
}
#else
private struct WindowSpotReader: UIViewRepresentable {
    let spot: WindowSpot
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        spot.view = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}
}
#endif

private enum ImagePull {
    case moved(CGFloat)
    case ended(CGFloat, speed: CGFloat)
}

private struct ScreenshotPage: View {
    let id: String
    let placeholder: PlatformImage?
    @Binding var isZoomed: Bool
    let onPull: (ImagePull) -> Void

    @State private var loaded: PlatformImage?

    private static func url(_ id: String) -> String { "https://images.igdb.com/igdb/image/upload/t_1080p/\(id).jpg" }

    static func sharpImage(_ id: String) -> PlatformImage? {
        CoverImageCache.shared.memoryCachedImage(for: url(id))
    }

    var body: some View {
        let sharp = loaded ?? Self.sharpImage(id)
        ZStack {
            if let image = sharp ?? placeholder {
                #if os(iOS)
                ZoomableImage(image: image, isZoomed: $isZoomed, onPull: onPull)
                #else
                // The sharp one fades in over the first one, which stays.
                if let placeholder {
                    Image(platformImage: placeholder)
                        .resizable()
                        .scaledToFit()
                }
                if let sharp {
                    Image(platformImage: sharp)
                        .resizable()
                        .scaledToFit()
                        .transition(.opacity)
                }
                #endif
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Screenshot")
        .accessibilityAddTraits(.isImage)
        .task(id: id) {
            let image = await CoverImageCache.shared.loadImage(from: Self.url(id))
            guard !Task.isCancelled, let image else { return }
            withAnimation(Motion.fade) { loaded = image }
        }
    }
}

#if os(iOS)
/// Pinch or double-tap to look closer.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    @Binding var isZoomed: Bool
    let onPull: (ImagePull) -> Void

    func makeUIView(context: Context) -> ZoomView {
        let view = ZoomView()
        view.onZoom = { isZoomed = $0 }
        view.onPull = onPull
        return view
    }

    func updateUIView(_ view: ZoomView, context: Context) {
        view.onZoom = { isZoomed = $0 }
        view.onPull = onPull
        view.show(image)
    }

    final class ZoomView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var onZoom: (Bool) -> Void = { _ in }
        var onPull: (ImagePull) -> Void = { _ in }
        private let picture = UIImageView()
        private lazy var pull = UIPanGestureRecognizer(target: self, action: #selector(pulled))
        private var laidOut = CGSize.zero
        private var wasZoomed = false

        init() {
            super.init(frame: .zero)
            delegate = self
            maximumZoomScale = 4
            showsVerticalScrollIndicator = false
            showsHorizontalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            // At its own size the pages take every drag.
            isScrollEnabled = false
            picture.contentMode = .scaleAspectFit
            addSubview(picture)
            let tap = UITapGestureRecognizer(target: self, action: #selector(toggle))
            tap.numberOfTapsRequired = 2
            addGestureRecognizer(tap)
            pull.delegate = self
            addGestureRecognizer(pull)
        }

        required init?(coder: NSCoder) { fatalError() }

        func show(_ image: UIImage) {
            guard picture.image !== image else { return }
            if picture.image != nil, window != nil {
                UIView.transition(with: picture, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    self.picture.image = image
                }
            } else {
                picture.image = image
            }
            laidOut = .zero
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // The screen turned or unfolded, or the sharper picture came: only the first resets the zoom.
            if laidOut != bounds.size, let image = picture.image {
                if zoomScale != 1, laidOut != .zero { zoomScale = 1 }
                if zoomScale == 1 {
                    picture.frame = CGRect(origin: .zero, size: ScreenshotViewer.fit(image.size, in: bounds.size).size)
                    contentSize = picture.frame.size
                }
                laidOut = bounds.size
            }
            center()
        }

        private func center() {
            let size = picture.frame.size
            let insets = UIEdgeInsets(
                top: max(0, (bounds.height - size.height) / 2), left: max(0, (bounds.width - size.width) / 2),
                bottom: 0, right: 0
            )
            if contentInset != insets { contentInset = insets }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center()
            let zoomed = zoomScale > 1.01
            isScrollEnabled = zoomed
            guard zoomed != wasZoomed else { return }
            wasZoomed = zoomed
            onZoom(zoomed)
        }

        override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard recognizer === pull else { return super.gestureRecognizerShouldBegin(recognizer) }
            let speed = pull.velocity(in: nil)
            return zoomScale <= 1.01 && speed.y > abs(speed.x)
        }

        @objc private func pulled() {
            let distance = pull.translation(in: nil).y
            switch pull.state {
            case .changed: onPull(.moved(distance))
            case .ended: onPull(.ended(distance, speed: pull.velocity(in: nil).y))
            case .cancelled, .failed: onPull(.ended(0, speed: 0))
            default: break
            }
        }

        @objc private func toggle(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1.01 {
                setZoomScale(1, animated: true)
            } else {
                let point = tap.location(in: picture)
                let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
                zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}
#endif
