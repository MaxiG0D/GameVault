import SwiftUI

/// Where the video and the other trailers go for a given space.
struct TrailerLayout: Equatable {
    enum Others: Equatable {
        case none
        /// Under the video, filling the rest of a tall screen.
        case grid(columns: Int)
        /// One line under the video.
        case row(height: CGFloat)
        /// Beside the video, when the screen is too short for a line under it.
        case column(width: CGFloat)
    }

    static let gap: CGFloat = 14
    static let ratio: CGFloat = 16 / 9

    let videoWidth: CGFloat
    let others: Others

    var videoHeight: CGFloat { videoWidth / Self.ratio }

    /// `titleHeight` is what a title adds under each picture, 0 without titles.
    init(size: CGSize, count: Int, titleHeight: CGFloat = 0) {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        guard count > 1 else {
            videoWidth = min(width, height * Self.ratio)
            others = .none
            return
        }

        let columns = width > 600 ? 3 : 2
        let cell = (width - Self.gap * CGFloat(columns + 1)) / CGFloat(columns) / Self.ratio + titleHeight
        if width / Self.ratio + 2 * cell + 3 * Self.gap <= height {
            videoWidth = width
            others = .grid(columns: columns)
            return
        }

        let rowHeight = min(120, max(76, height * 0.17)) + titleHeight
        let aboveRow = min(width, (height - rowHeight - 2 * Self.gap) * Self.ratio)
        let columnWidth = min(200, max(136, width * 0.2))
        let besideColumn = min(width - columnWidth - 2 * Self.gap, height * Self.ratio)
        if aboveRow >= besideColumn {
            videoWidth = max(aboveRow, 1)
            others = .row(height: rowHeight)
        } else {
            videoWidth = max(besideColumn, 1)
            others = .column(width: columnWidth)
        }
    }
}

/// Plays a game's trailers over everything else, on black.
struct TrailerPlayerView: View {
    /// What the clock goes back to on the way out.
    let pageColorScheme: ColorScheme
    let onClosed: () -> Void

    private enum Phase: Equatable {
        case loading, ready, offline, unavailable
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(TrailerSettings.showsTitlesKey) private var showsTitles = true
    @ScaledMetric(relativeTo: .subheadline) private var titleLine: CGFloat = 18
    @State private var trailers: [GameTrailer]
    @State private var current: GameTrailer
    @State private var phase = Phase.loading
    @State private var player = TrailerWebPlayer()
    @State private var isShown = false
    @State private var isClosing = false
    /// Turns the clock and the close button white.
    @State private var isDark = false

    init?(trailers: [GameTrailer], pageColorScheme: ColorScheme, onClosed: @escaping () -> Void) {
        guard let first = trailers.first else { return nil }
        _trailers = State(initialValue: trailers)
        _current = State(initialValue: first)
        self.pageColorScheme = pageColorScheme
        self.onClosed = onClosed
    }

    var body: some View {
        content
            .opacity(isShown ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? Motion.fade : Motion.panel) { isShown = true }
                Task {
                    // Halfway through the fade, so the clock is never white on white.
                    try? await Task.sleep(for: .milliseconds(110))
                    if !isClosing { isDark = true }
                }
                start()
            }
            .onDisappear { player.stop() }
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
                .accessibilityLabel("Close Trailer")
            }
            .padding(.horizontal, 12)
            .frame(height: 52)

            stage
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .background { TitlebarFade(isHidden: isShown, duration: reduceMotion ? 0.18 : 0.32) }
        #else
        NavigationStack {
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.ignoresSafeArea())
                .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close Trailer", systemImage: "xmark", action: close)
                            .tint(.white)
                    }
                }
        }
        .preferredColorScheme(isDark ? .dark : pageColorScheme)
        #endif
    }

    private static let titleGap: CGFloat = 8
    private var titleHeight: CGFloat { showsTitles ? titleLine + Self.titleGap : 0 }

    private var stage: some View {
        GeometryReader { proxy in
            let layout = TrailerLayout(size: proxy.size, count: trailers.count, titleHeight: titleHeight)
            Group {
                switch layout.others {
                case .none:
                    video(layout)
                case .grid(let columns):
                    VStack(spacing: 0) {
                        video(layout)
                        ScrollView {
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: TrailerLayout.gap), count: columns),
                                spacing: TrailerLayout.gap
                            ) {
                                thumbnails()
                            }
                            .padding(TrailerLayout.gap)
                        }
                    }
                case .row(let height):
                    VStack(spacing: 0) {
                        video(layout)
                        ScrollView(.horizontal) {
                            HStack(spacing: TrailerLayout.gap) { thumbnails(width: (height - titleHeight) * TrailerLayout.ratio) }
                                .frame(height: height)
                                .padding(.vertical, TrailerLayout.gap)
                                .padding(.horizontal, 4)
                        }
                        .scrollIndicators(.hidden)
                        .frame(width: layout.videoWidth)
                    }
                case .column(let width):
                    HStack(spacing: 0) {
                        video(layout)
                        ScrollView {
                            VStack(spacing: TrailerLayout.gap) { thumbnails() }
                                .frame(width: width)
                                .padding(.horizontal, TrailerLayout.gap)
                                .padding(.vertical, 4)
                        }
                        .scrollIndicators(.hidden)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .environment(\.colorScheme, .dark)
    }

    private func video(_ layout: TrailerLayout) -> some View {
        ZStack {
            Color.black
            switch phase {
            case .loading, .ready:
                TrailerThumbnail(trailer: current)
                    .opacity(phase == .ready ? 0 : 1)
                TrailerWebView(player: player)
                    .opacity(phase == .ready ? 1 : 0)
                    .accessibilityLabel(current.name)
            case .offline:
                failure("No Connection", systemImage: "wifi.slash") {
                    Button("Try Again", action: start)
                }
            case .unavailable:
                failure("Only on YouTube", systemImage: "play.slash") {
                    if let url = current.youTubeURL {
                        Link("Open YouTube", destination: url)
                    }
                }
            }
        }
        .frame(width: layout.videoWidth, height: layout.videoHeight)
        .clipped()
    }

    private func failure(_ title: String, systemImage: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            action()
                .buttonStyle(.glass)
                .controlSize(.large)
        }
    }

    private func thumbnails(width: CGFloat? = nil) -> some View {
        ForEach(trailers) { trailer in
            Button {
                select(trailer)
            } label: {
                VStack(alignment: .leading, spacing: Self.titleGap) {
                    TrailerThumbnail(trailer: trailer)
                        .aspectRatio(TrailerLayout.ratio, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(.white, lineWidth: 2)
                                .padding(-4)
                                .opacity(trailer == current ? 1 : 0)
                        }
                    if showsTitles {
                        Text(TrailerStore.shared.title(for: trailer))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(trailer == current ? 1 : 0.7))
                            .lineLimit(1)
                            .frame(height: titleLine)
                            .contentTransition(.opacity)
                            .animation(Motion.fade, value: TrailerStore.shared.title(for: trailer))
                    }
                }
                .frame(width: width)
                .contentShape(Rectangle())
            }
            .buttonStyle(TactileButtonStyle())
            .accessibilityLabel(TrailerStore.shared.title(for: trailer))
            .accessibilityAddTraits(trailer == current ? .isSelected : [])
        }
    }

    private func start() {
        withAnimation(Motion.fade) { phase = .loading }
        player.onEvent = handle
        player.load(current)
    }

    private func handle(_ event: TrailerWebPlayer.Event) {
        guard !isClosing else { return }
        switch event {
        case .ready:
            withAnimation(Motion.fade) { phase = .ready }
            player.play()
        case .playing:
            withAnimation(Motion.fade) { phase = .ready }
        case .offline:
            withAnimation(Motion.fade) { phase = .offline }
        case .unavailable(let id):
            skip(id)
        }
    }

    /// Moves on to the next trailer, and leaves the one that won't play out from now on.
    private func skip(_ id: String) {
        guard let index = trailers.firstIndex(where: { $0.id == id }) else { return }
        TrailerStore.shared.markBlocked(trailers[index])
        guard trailers.count > 1 else {
            withAnimation(Motion.fade) { phase = .unavailable }
            return
        }
        withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
            trailers.remove(at: index)
            if current.id == id { current = trailers[min(index, trailers.count - 1)] }
        }
        start()
    }

    private func select(_ trailer: GameTrailer) {
        guard trailer != current else { return }
        let isLoaded = phase == .ready
        withAnimation(Motion.fade) { current = trailer }
        if isLoaded {
            player.change(to: trailer)
        } else {
            start()
        }
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        player.webView.pauseAllMediaPlayback()
        isDark = false
        withAnimation(reduceMotion ? Motion.fade : Motion.panel, completionCriteria: .logicallyComplete) {
            isShown = false
        } completion: {
            onClosed()
        }
    }
}

#if os(macOS)
/// Fades the window's bar with the player. SwiftUI can only switch it on and off, which snaps.
private struct TitlebarFade: NSViewRepresentable {
    let isHidden: Bool
    let duration: TimeInterval

    final class BarView: NSView {
        var wantsBarHidden = false
        var duration: TimeInterval = 0
        private weak var bar: NSView?
        private weak var hiddenToolbar: NSToolbar?
        private var isBarHidden = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // Full screen moves the bar, so it is put back before the change and hidden again after.
            let center = NotificationCenter.default
            for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(restore), name: name, object: window)
            }
            for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(apply), name: name, object: window)
            }
            apply()
        }

        @objc func apply() {
            let hidden = wantsBarHidden
            guard hidden != isBarHidden else { return }
            // In full screen the toolbar is in a window of its own.
            if let window, window.styleMask.contains(.fullScreen) {
                isBarHidden = hidden
                window.toolbar?.isVisible = !hidden
                hiddenToolbar = hidden ? window.toolbar : nil
                return
            }
            bar = bar ?? window?.standardWindowButton(.closeButton)?.superview?.superview
            guard let bar else { return }
            isBarHidden = hidden
            if !hidden { bar.isHidden = false }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                bar.animator().alphaValue = hidden ? 0 : 1
            } completionHandler: { [weak self] in
                // A see-through bar would still take the clicks meant for the close button.
                MainActor.assumeIsolated {
                    if self?.isBarHidden == true { self?.bar?.isHidden = true }
                }
            }
        }

        @objc func restore() {
            isBarHidden = false
            bar?.isHidden = false
            bar?.alphaValue = 1
            hiddenToolbar?.isVisible = true
        }
    }

    func makeNSView(context: Context) -> BarView { BarView() }
    func updateNSView(_ view: BarView, context: Context) {
        view.wantsBarHidden = isHidden
        view.duration = duration
        view.apply()
    }

    static func dismantleNSView(_ view: BarView, coordinator: ()) { view.restore() }
}
#endif

private struct TrailerThumbnail: View {
    let trailer: GameTrailer

    @State private var loaded: PlatformImage?

    /// Ready in the first frame when the game's page has already fetched it.
    private var image: PlatformImage? {
        loaded ?? trailer.thumbnailURLStrings.lazy.compactMap(CoverImageCache.shared.memoryCachedImage).first
    }

    var body: some View {
        Color.white.opacity(0.08)
            .overlay {
                if let image {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .onChange(of: trailer) { loaded = nil }
            .task(id: trailer) {
                guard image == nil else { return }
                let fetched = await trailer.loadThumbnail()
                guard !Task.isCancelled else { return }
                withAnimation(Motion.fade) { loaded = fetched }
            }
    }
}
