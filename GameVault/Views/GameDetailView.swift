import SwiftData
import SwiftUI

struct GameDetailView: View {
    @Bindable var game: GameEntry
    var isExpandedLayout: Bool = false
    var onDeleteDismiss: (() -> Void)? = nil
    var onCloseInspector: (() -> Void)? = nil
    /// Set when the view has grown out of a card: two columns, floating buttons, no backdrop of its own.
    var grow: GrowSlots? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppCoordinator.self) private var coordinator

    @FocusState private var isReviewFocused: Bool
    @State private var isSummaryExpanded = false
    @State private var isReviewUnlocked = false
    @State private var showAllSessions = false
    @State private var expandedDays: Set<Date> = []
    @State private var showingDeleteConfirm = false
    @State private var showingCustomTTB = false
    @State private var customTTBHoursText = ""
    @State private var isRefreshingIGDB = false
    @State private var showingIGDBMatchPicker = false
    @State private var igdbFeedbackMessage: String?
    @State private var igdbErrorMessage: String?
    @State private var refreshTask: Task<Void, Never>?
    @State private var loadedCoverImage: PlatformImage?
    @State private var loadedCoverURLString: String?
    @State private var sideInsets = EdgeInsets()
    @State private var isOnScreen = false
    @State private var mediaImages: [DetailMedia.Item: PlatformImage] = [:]
    @State private var missingImages: Set<DetailMedia.Item> = []
    /// The banner still sits behind the clock in the Duo's side strip.
    @State private var isArtBehindClock = true
    @State private var isArtDarkBehindClock: Bool?
    @State private var clockOwner = UUID()

    private var heroCoverImage: PlatformImage? {
        guard let urlString = game.coverURLString, !urlString.isEmpty else { return nil }
        if let memoryHit = CoverImageCache.shared.memoryCachedImage(for: urlString) {
            return memoryHit
        }
        return loadedCoverURLString == urlString ? loadedCoverImage : nil
    }

    private var backdropStyle: CoverBackdropStyle {
        coordinator.coverBackdropStyle
    }

    private var usesHeroBanner: Bool {
        backdropStyle != .off && heroCoverImage != nil
    }

    /// Nil leaves the clock and battery to the system. iOS doesn't adapt them to the art by itself.
    private var clockScheme: ColorScheme? {
        guard isOnScreen, grow == nil, sideInsets.trailing > 40, usesHeroBanner, isArtBehindClock,
              coordinator.editingGameID == nil, !showingIGDBMatchPicker,
              let isArtDarkBehindClock else { return nil }
        return isArtDarkBehindClock ? .dark : .light
    }

    private var usesFrostedMetrics: Bool {
        (backdropStyle == .featheredHero || backdropStyle == .fullContinuation) && heroCoverImage != nil
    }

    private var usesFrostedLowerCards: Bool {
        backdropStyle == .fullContinuation && heroCoverImage != nil
    }

    private var metricsCardBackground: Color {
        usesFrostedMetrics ? .gvFrostedSurface : .gvCardBackground
    }

    private var metricsCardBorder: Color {
        usesFrostedMetrics ? .gvFrostedBorder : .gvBorder
    }

    private var lowerCardBackground: Color {
        usesFrostedLowerCards ? .gvFrostedSurface : .gvCardBackground
    }

    private var lowerCardBorder: Color {
        usesFrostedLowerCards ? .gvFrostedBorder : .gvBorder
    }

    private var secondaryReadabilityColor: Color {
        if usesFrostedLowerCards && colorScheme == .light {
            return Color.primary.opacity(0.72)
        }
        return .secondary
    }

    private var trimmedSummary: String {
        game.summary.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedGenres: String {
        game.genres.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedReview: String {
        game.reviewText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasAboutContent: Bool {
        !trimmedSummary.isEmpty || !trimmedGenres.isEmpty
    }

    private var showsRatingAndReview: Bool {
        game.status == .completed
            || game.rating != nil
            || !trimmedReview.isEmpty
            || isReviewUnlocked
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            Color.clear
                                .frame(height: 0)
                                .id("detailTop")

                            if let igdbFeedbackMessage {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(GameStatus.completed.tintColor)
                                    Text(igdbFeedbackMessage)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    usesHeroBanner ? Color.gvFrostedSurface : Color.gvSecondaryBackground,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(usesHeroBanner ? Color.gvFrostedBorder : Color.gvBorder, lineWidth: 0.5)
                                )
                                .padding(.bottom, 12)
                                .transition(.opacity)
                            }

                            if grow != nil {
                                growColumns
                            } else {
                                headerBlock
                                    .padding(.bottom, isExpandedLayout ? 22 : 18)

                                detailControls

                                sessionsSection

                                aboutBlock
                            }
                        }
                        .padding(.horizontal, isExpandedLayout ? 26 : 20)
                        .padding(.top, isExpandedLayout ? 22 : 16)
                        .padding(.bottom, grow == nil ? 40 : 30)
                        .frame(maxWidth: grow != nil ? .infinity : (isExpandedLayout ? 720 : 640), alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: isExpandedLayout ? .center : .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { grow?.reportHeight($0) }
                    }
                    .frame(maxWidth: .infinity)
                    .background(alignment: .top) {
                        if grow == nil, let heroImage = heroCoverImage, backdropStyle != .off {
                            let topBleed: CGFloat = (onCloseInspector == nil) ? 140 : 0
                            let bannerHeight: CGFloat = {
                                if backdropStyle == .featheredHero {
                                    return isExpandedLayout ? 390 : 320
                                }
                                return isExpandedLayout ? 236 : 196
                            }()
                            GameHeroBannerLayer(image: heroImage, style: backdropStyle)
                                .frame(height: bannerHeight + topBleed)
                                .frame(maxWidth: .infinity)
                                // Only the art runs behind the Duo's side strip.
                                .padding(.leading, -sideInsets.leading)
                                .padding(.trailing, -sideInsets.trailing)
                                .offset(y: -topBleed)
                        }
                    }
                }
                .scrollClipDisabled(grow == nil)
                // A card fitted to its content must not make room for a scroll bar and rewrap.
                .scrollIndicators(grow?.style == .compact ? .hidden : .automatic)
                .scrollBounceBehavior(grow == nil ? .automatic : .basedOnSize)
                .onGeometryChange(for: EdgeInsets.self) { proxy in
                    EdgeInsets(top: 0, leading: proxy.safeAreaInsets.leading, bottom: 0, trailing: proxy.safeAreaInsets.trailing)
                } action: { sideInsets = $0 }
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                    guard grow == nil else { return }
                    // Two lines, so resting on one can't flip the clock back and forth.
                    let leaves: CGFloat = backdropStyle == .featheredHero ? 80 : 28
                    if isArtBehindClock, y > leaves {
                        isArtBehindClock = false
                    } else if !isArtBehindClock, y < leaves - 6 {
                        isArtBehindClock = true
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: game.id) { _, _ in
                    isSummaryExpanded = false
                    isReviewFocused = false
                    isReviewUnlocked = false
                    showAllSessions = false
                    expandedDays = []
                    refreshTask?.cancel()
                    refreshTask = nil
                    isRefreshingIGDB = false
                    igdbFeedbackMessage = nil
                    scrollProxy.scrollTo("detailTop", anchor: .top)
                }
            }
        }
        .background {
            if grow == nil {
                GameDetailLowerBackdrop(image: heroCoverImage, style: backdropStyle)
                    .ignoresSafeArea()
            }
        }
        .overlay(alignment: .topTrailing) {
            if grow != nil, let onCloseInspector {
                floatingButtons(onClose: onCloseInspector)
            }
        }
        .task(id: game.coverURLString) {
            guard let urlString = game.coverURLString, !urlString.isEmpty else {
                loadedCoverImage = nil
                loadedCoverURLString = nil
                return
            }
            if let memoryHit = CoverImageCache.shared.memoryCachedImage(for: urlString) {
                loadedCoverURLString = urlString
                loadedCoverImage = memoryHit
                return
            }
            loadedCoverImage = nil
            loadedCoverURLString = nil
            let loaded = await CoverImageCache.shared.loadImage(from: urlString)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                loadedCoverURLString = urlString
                loadedCoverImage = loaded
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .background { ScreenPresence(isOnScreen: $isOnScreen).frame(width: 0, height: 0) }
        .onDisappear { StatusBarTint.release(clockOwner) }
        .onChange(of: heroCoverImage, initial: true) { _, image in
            isArtDarkBehindClock = image?.cgImage.flatMap(GameHeroBannerLayer.isDarkBehindClock)
        }
        .onChange(of: clockScheme, initial: true) { _, scheme in
            StatusBarTint.set(scheme, for: clockOwner)
        }
        #endif
        .toolbar {
            if onCloseInspector == nil {
                ToolbarItem(placement: .primaryAction) {
                    optionsMenuButton
                }
            }
        }
        .sheet(isPresented: $showingIGDBMatchPicker) {
            IGDBMatchPickerSheet(
                initialQuery: game.title,
                currentIGDBId: game.igdbId
            ) { metadata in
                applyIGDBRefresh(metadata, banner: "Matched and updated from IGDB")
            }
            .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
        }
        .alert(
            "IGDB Update Failed",
            isPresented: Binding(
                get: { igdbErrorMessage != nil },
                set: { if !$0 { igdbErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(igdbErrorMessage ?? "")
        }
        .confirmationDialog(
            "Delete \(game.title)?",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Game", role: .destructive) {
                if coordinator.selectedGameID == game.id {
                    coordinator.selectedGameID = nil
                }
                modelContext.delete(game)
                try? modelContext.save()
                SharedModelContainer.reloadWidgets()
                onDeleteDismiss?()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the game, its sessions, and review.")
        }
        .alert("Set Time to Beat (Hours)", isPresented: $showingCustomTTB) {
            TextField("e.g. 24.5", text: $customTTBHoursText)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            Button("Save") {
                if let hours = Double(customTTBHoursText.trimmingCharacters(in: .whitespaces)), hours > 0 {
                    game.ttbCustomSeconds = Int((hours * 3600).rounded())
                    game.updatedAt = .now
                    try? modelContext.save()
                    SharedModelContainer.reloadWidgets()
                }
            }
            if game.ttbCustomSeconds != nil {
                Button("Clear Override", role: .destructive) {
                    game.ttbCustomSeconds = nil
                    game.updatedAt = .now
                    try? modelContext.save()
                    SharedModelContainer.reloadWidgets()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var optionsMenuButton: some View {
        HStack(spacing: 8) {
            if isRefreshingIGDB {
                ProgressView()
                    .controlSize(.small)
            }
            Menu {
                Button("Edit Details", systemImage: "pencil") {
                    openEditDetails()
                }
                Button("Log Session…", systemImage: "clock") {
                    openLogSession()
                }
                Button("Refresh Metadata from IGDB", systemImage: "arrow.clockwise") {
                    triggerIGDBRefresh()
                }
                .disabled(isRefreshingIGDB)
                if !showsRatingAndReview {
                    Button("Rate & Review", systemImage: "star") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            isReviewUnlocked = true
                        }
                    }
                }
                Divider()
                Button("Delete Game", systemImage: "trash", role: .destructive) {
                    showingDeleteConfirm = true
                }
            } label: {
                if grow != nil {
                    // The icon alone takes taps only on its three dots, not the whole circle drawn around it.
                    Image(systemName: "ellipsis")
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                } else {
                    Image(systemName: "ellipsis")
                }
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("Game Options")
        }
    }

    private func openLogSession() {
        coordinator.openLogSession(for: game.id)
    }

    private func openEditDetails() {
        coordinator.editingGameID = game.id
    }

    private var headerBlock: some View {
        HStack(alignment: .top, spacing: isExpandedLayout ? 20 : 16) {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: isExpandedLayout ? 136 : 98,
                cornerRadius: isExpandedLayout ? 11 : 9,
                badgeText: game.releaseCountdownLabel,
                elevation: .hero
            )

            headerText
        }
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: isExpandedLayout ? 6 : 4) {
            Text(game.title)
                .font(grow != nil ? .largeTitle.weight(.bold) : (isExpandedLayout ? .title.weight(.bold) : .title2.weight(.bold)))
                .foregroundStyle(usesHeroBanner ? Color.white : Color.primary)
                .shadow(color: usesHeroBanner ? .black.opacity(0.45) : .clear, radius: 6, x: 0, y: 1)
                .fixedSize(horizontal: false, vertical: true)

            if !game.byline.isEmpty {
                Text(game.byline)
                    .font(isExpandedLayout ? .callout : .subheadline)
                    .foregroundStyle(usesHeroBanner ? Color.white.opacity(0.86) : Color.secondary)
                    .shadow(color: usesHeroBanner ? .black.opacity(0.40) : .clear, radius: 5, x: 0, y: 1)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if game.isUnreleased {
                Text("Releases \(DurationFormatter.releaseMonthYear(from: game.releaseDate))")
                    .font(.caption)
                    .foregroundStyle(usesHeroBanner ? Color.white.opacity(0.80) : Color.secondary)
                    .padding(.top, 1)
            }

            if grow == nil {
                Spacer(minLength: 0)
            }

            Group {
                if grow != nil {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { statusAndTrailer }
                        VStack(alignment: .leading, spacing: 8) { statusAndTrailer }
                    }
                } else {
                    HStack(spacing: isExpandedLayout ? 10 : 8) { statusAndTrailer }
                }
            }
            .animation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion), value: game.trailers.isEmpty)
            .padding(.top, isExpandedLayout ? 10 : 8)
        }
        .padding(.top, isExpandedLayout ? 6 : 4)
        // Beside the small cover, the buttons sit level with its bottom edge.
        .frame(minHeight: grow == nil ? (isExpandedLayout ? 204 : 147) : nil, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: game.igdbId) {
            guard let id = game.igdbId else { return }
            await TrailerStore.shared.refresh([id])
            // So the player opens with its pictures and titles in place.
            let (trailers, name) = (game.trailers, game.title)
            async let titles: Void = TrailerStore.shared.refreshTitles(trailers, game: name)
            await withTaskGroup { group in
                for trailer in trailers {
                    group.addTask { await trailer.loadThumbnail() }
                }
            }
            await titles
            guard grow?.style == .artwork else { return }
            let media = DetailMedia(game: game)
            let images = await media.loadImages()
            guard !Task.isCancelled else { return }
            withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                mediaImages = images
                // A picture that could not load leaves no empty box behind.
                missingImages = Set(media.items.filter { images[$0] == nil })
            }
        }
    }

    @ViewBuilder
    private var statusAndTrailer: some View {
        statusMenu

        if !game.trailers.isEmpty {
            trailerButton
                .transition(.opacity)
        }
    }

    private var trailerButton: some View {
        Button {
            coordinator.playingTrailers = game.trailers
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "play.fill")
                    .font(.system(size: isExpandedLayout ? 11 : 10.5))
                Text("Trailer")
                    .font(isExpandedLayout ? .callout.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(usesHeroBanner ? Color.white : Color.primary)
            .padding(.horizontal, isExpandedLayout ? 15 : 11)
            .padding(.vertical, isExpandedLayout ? 9 : 8.5)
            .frame(minHeight: 36)
            .background(
                usesHeroBanner ? Color.black.opacity(0.42) : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(usesHeroBanner ? Color.white.opacity(0.28) : Color.primary.opacity(0.14), lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(TactileButtonStyle())
        .accessibilityLabel("Play Trailer")
    }

    private var statusMenu: some View {
        Menu {
            ForEach(GameStatus.allCases) { status in
                Button {
                    let allGames = (try? modelContext.fetch(FetchDescriptor<GameEntry>())) ?? []
                    let nextOrder = (allGames.filter { $0.status == .queued }.map(\.queueOrder).max() ?? -1) + 1
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        game.transitionStatus(to: status, nextQueueOrder: nextOrder)
                        try? modelContext.save()
                    }
                    SharedModelContainer.reloadWidgets()
                } label: {
                    Label(status.displayName, systemImage: status == game.status ? "checkmark" : status.systemImage)
                }
            }
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(usesHeroBanner ? game.status.bannerDotColor : game.status.tintColor)
                    .frame(width: 7.5, height: 7.5)
                Text(game.status.displayName)
                    .font(isExpandedLayout ? .callout.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.down")
                    .font(.system(size: isExpandedLayout ? 11 : 10.5, weight: .semibold))
                    .opacity(0.78)
            }
            .foregroundStyle(usesHeroBanner ? Color.white : game.status.tintColor)
            .padding(.horizontal, isExpandedLayout ? 15 : 11)
            .padding(.vertical, isExpandedLayout ? 9 : 8.5)
            .frame(minHeight: 36)
            .background(
                usesHeroBanner
                    ? Color.black.opacity(0.42)
                    : game.status.tintColor.opacity(colorScheme == .dark ? 0.18 : 0.12),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        usesHeroBanner
                            ? Color.white.opacity(0.28)
                            : game.status.tintColor.opacity(0.32),
                        lineWidth: 0.5
                    )
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailControls: some View {
        metricsBar

        actionStrip
            .padding(.bottom, 16)

        if showsRatingAndReview {
            ratingSection

            myReviewSection
                .padding(.top, 18)

            GVHairline()
                .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private var aboutBlock: some View {
        if hasAboutContent {
            GVHairline()
                .padding(.vertical, 16)

            aboutGameSection
        }
    }

    private var growColumns: some View {
        HStack(alignment: .top, spacing: 30) {
            VStack(alignment: .leading, spacing: 24) {
                CoverPosterView(
                    title: game.title,
                    urlString: game.coverURLString,
                    cornerRadius: 16,
                    badgeText: game.releaseCountdownLabel,
                    elevation: .hero
                )
                .gvGrowSlot(grow, .cover)

                if !sessionsSitBesideCover {
                    waitingSessions
                }

                if grow?.style == .artwork {
                    let media = DetailMedia(game: game)
                    let small = media.small.filter { !missingImages.contains($0) }
                    if !small.isEmpty {
                        VStack(spacing: 12) {
                            ForEach(small, id: \.self) { mediaTile($0, isLarge: false) }
                        }
                    }
                }
            }
            .frame(width: grow?.coverWidth)

            VStack(alignment: .leading, spacing: 0) {
                headerText
                    .padding(.bottom, 22)

                detailControls

                if hasAboutContent {
                    aboutGameSection
                }

                if grow?.style == .artwork, let large = DetailMedia(game: game).large, !missingImages.contains(large) {
                    mediaTile(large, isLarge: true)
                        .padding(.top, 24)
                }

                if sessionsSitBesideCover {
                    waitingSessions
                        .padding(.top, 24)
                }
            }
            .padding(.top, 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Opening a day under the cover would otherwise redraw this column a fraction of a pixel off.
            .geometryGroup()
        }
    }

    /// A compact card puts a few of them under About. A long list, or a rating and review above, would push them
    /// out of sight there, so then they stay under the cover.
    private var sessionsSitBesideCover: Bool {
        grow?.style == .compact && !showsRatingAndReview && game.sortedSessions.groupedByDay().count <= 4
    }

    private var waitingSessions: some View {
        sessionsSection
            .opacity(grow?.showsSessions == true ? 1 : 0)
            .allowsHitTesting(grow?.showsSessions == true)
    }

    private func mediaTile(_ item: DetailMedia.Item, isLarge: Bool) -> some View {
        let cached = DetailMedia(game: game).cachedImages
        return DetailMediaTile(item: item, isLarge: isLarge, image: mediaImages[item] ?? cached[item], all: TrailerStore.shared.media(for: game.igdbId))
    }

    private func floatingButtons(onClose: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            optionsMenuButton
                .menuStyle(.button)
                .buttonStyle(.plain)
                .frame(width: 36, height: 36)
                .background(.black.opacity(0.32), in: Circle())

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.black.opacity(0.32), in: Circle())
            .keyboardShortcut(coordinator.isShowingMedia ? nil : .cancelAction)
            // Escape closes the trailer or screenshot first.
            .accessibilityLabel("Close Details")
        }
        .font(.system(size: 14, weight: .semibold))
        .padding(14)
    }

    private var metricsBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                Button {
                    openLogSession()
                } label: {
                    metricColumn(
                        value: DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds),
                        label: "Played"
                    )
                }
                .buttonStyle(.plain)

                dividerLine

                Menu {
                    ForEach(TimeToBeatMode.allCases) { mode in
                        if let secs = game.ttbSeconds(for: mode), secs > 0 {
                            Button {
                                withAnimation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion)) {
                                    game.ttbCustomSeconds = nil
                                    game.preferredTTBMode = mode
                                    game.updatedAt = .now
                                    try? modelContext.save()
                                }
                                SharedModelContainer.reloadWidgets()
                            } label: {
                                let isActive = game.ttbCustomSeconds == nil && game.preferredTTBMode == mode
                                if isActive {
                                    Label(
                                        "\(mode.displayName) · \(DurationFormatter.hoursCompact(seconds: secs))",
                                        systemImage: "checkmark"
                                    )
                                } else {
                                    Text("\(mode.displayName) · \(DurationFormatter.hoursCompact(seconds: secs))")
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Set Custom Estimate…") {
                        if let hours = game.effectiveTTBHours {
                            customTTBHoursText = String(format: "%.1f", hours)
                        } else {
                            customTTBHoursText = ""
                        }
                        showingCustomTTB = true
                    }
                } label: {
                    metricColumn(
                        value: game.effectiveTTBSeconds.map { DurationFormatter.estimatedHours(seconds: $0) } ?? "—",
                        label: game.ttbCustomSeconds != nil ? "Custom" : "To Beat",
                        showsPickerChevron: true
                    )
                }
                .buttonStyle(.plain)

                dividerLine

                metricColumn(
                    value: game.progressFraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—",
                    label: "Progress"
                )
            }

            if let fraction = game.progressFraction {
                ThinProgressBar(fraction: fraction, height: 3, tint: game.status.tintColor)
                    .padding(.horizontal, 12)
            }
        }
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(metricsCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(metricsCardBorder, lineWidth: 0.5)
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.25 : 0.06),
            radius: 6,
            x: 0,
            y: 2
        )
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.gvSeparator)
            .frame(width: 0.5, height: 30)
    }

    private func metricColumn(value: String, label: String, showsPickerChevron: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(isExpandedLayout ? .title3.weight(.bold) : .headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)
                .geometryGroup()
            HStack(spacing: 3) {
                Text(label)
                if showsPickerChevron {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 7, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    /// The wide card over cover art, where tinted text on a tinted fill looks disabled.
    private var isOnDarkCard: Bool {
        grow != nil && colorScheme == .dark
    }

    private var actionStrip: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                actionButtons(logLabel: "Log Session")
                actionButtons(logLabel: "Log Session", spacing: 6, sidePadding: 10)
                actionButtons(logLabel: "Log", spacing: 4, sidePadding: 8)
            }
            .padding(.top, 14)
            .padding(.bottom, 12)
            GVHairline()
        }
    }

    private func actionButtons(logLabel: String, spacing: CGFloat = 8, sidePadding: CGFloat = 14) -> some View {
        HStack(spacing: spacing) {
            Button {
                openLogSession()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.bold))
                    Text(logLabel)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(isOnDarkCard ? Color.white : Color.accentColor)
                .padding(.horizontal, sidePadding)
                .padding(.vertical, 9)
                .frame(minHeight: 38)
                .background(
                    isOnDarkCard
                        ? Color.accentColor
                        : (usesFrostedLowerCards && colorScheme == .light)
                            ? Color.white.opacity(0.78)
                            : Color.accentColor.opacity(colorScheme == .dark ? 0.16 : 0.11),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 0.5)
                )
            }
            .buttonStyle(TactileButtonStyle())
            .accessibilityLabel("Log Session")
            .layoutPriority(1)

            Spacer(minLength: 0)
                .layoutPriority(-1)

            quickStepButton(label: "+30m", seconds: 30 * 60, sidePadding: sidePadding - 1)
            quickStepButton(label: "+1h", seconds: 60 * 60, sidePadding: sidePadding - 1)
        }
    }

    private func quickStepButton(label: String, seconds: Int, sidePadding: CGFloat) -> some View {
        Button {
            withAnimation(Motion.resolve(Motion.heroPromote, reduceMotion: reduceMotion)) {
                game.logSession(durationSeconds: seconds, in: modelContext)
                try? modelContext.save()
            }
            SharedModelContainer.reloadWidgets()
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(.primary)
                .padding(.horizontal, sidePadding)
                .padding(.vertical, 9)
                .frame(minHeight: 38)
                .background(lowerCardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(lowerCardBorder, lineWidth: 0.5)
                )
        }
        .buttonStyle(TactileButtonStyle())
    }

    private var ratingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Rating")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(game.rating.map { "\($0) / 10" } ?? "Unrated")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }

            TenStarRatingView(
                rating: Binding(
                    get: { game.rating },
                    set: { game.setRating($0) }
                ),
                starSize: isExpandedLayout ? 22 : 19,
                onChange: {
                    try? modelContext.save()
                }
            )
        }
    }

    private var myReviewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("My Review")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if isReviewFocused {
                    Button("Done") {
                        isReviewFocused = false
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                } else if !trimmedReview.isEmpty, let updated = game.reviewUpdatedAt {
                    Text("Updated \(DurationFormatter.shortDay(from: updated))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            TextField(
                "Write your review or notes…",
                text: Binding(
                    get: { game.reviewText },
                    set: { newValue in
                        guard game.reviewText != newValue else { return }
                        game.reviewText = newValue
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        game.reviewUpdatedAt = trimmed.isEmpty ? nil : .now
                        game.updatedAt = .now
                        try? modelContext.save()
                    }
                ),
                axis: .vertical
            )
            .focused($isReviewFocused)
            .textFieldStyle(.plain)
            .font(.subheadline)
            .foregroundStyle(.primary)
            .lineSpacing(4)
            .lineLimit(3...14)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(
                lowerCardBackground,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isReviewFocused ? Color.accentColor.opacity(0.55) : lowerCardBorder,
                        lineWidth: isReviewFocused ? 1 : 0.5
                    )
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.18 : 0.045),
                radius: 4,
                x: 0,
                y: 1.5
            )
            .animation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion), value: isReviewFocused)
        }
    }

    private var aboutGameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("About the Game")
                .font(.subheadline.weight(.semibold))

            if !trimmedSummary.isEmpty {
                Text(trimmedSummary)
                    .font(.subheadline)
                    .foregroundStyle(secondaryReadabilityColor)
                    .lineSpacing(3.5)
                    .lineLimit(isSummaryExpanded ? nil : 4)

                if trimmedSummary.count > 180 || trimmedSummary.contains("\n") {
                    Button(isSummaryExpanded ? "Show Less" : "Show More") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            isSummaryExpanded.toggle()
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                }
            }

            if !trimmedGenres.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Genres")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary.opacity(0.8))
                    Text(trimmedGenres)
                        .foregroundStyle(secondaryReadabilityColor)
                }
                .font(.caption)
                .padding(.top, trimmedSummary.isEmpty ? 0 : 2)
            }
        }
    }

    private var sessionsSection: some View {
        let allSessions = game.sortedSessions
        let allDays = allSessions.groupedByDay()
        let visibleDays = showAllSessions ? allDays : Array(allDays.prefix(8))

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Sessions")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let started = game.startedAt {
                    Text("Started \(DurationFormatter.shortDay(from: started))")
                        .font(.caption)
                        .foregroundStyle(secondaryReadabilityColor)
                        .monospacedDigit()
                }
            }

            if allSessions.isEmpty {
                Text("No sessions logged yet.")
                    .font(.caption)
                    .foregroundStyle(secondaryReadabilityColor)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(visibleDays) { day in
                        sessionDayRows(day)

                        if day.id != visibleDays.last?.id {
                            GVHairline()
                        }
                    }
                }

                if allDays.count > 8 {
                    Button(showAllSessions ? "Show Fewer" : "Show All \(allSessions.count) Sessions") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            showAllSessions.toggle()
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
        }
    }

    /// One row for a day. A day with several sessions opens to list them.
    @ViewBuilder
    private func sessionDayRows(_ day: SessionDay) -> some View {
        let date = DurationFormatter.shortDay(from: day.id)
        if day.sessions.count == 1, let session = day.sessions.first {
            sessionRow(date, note: session.trimmedNote, seconds: session.durationSeconds)
                .contextMenu { deleteSessionButton(session) }
        } else {
            let isExpanded = expandedDays.contains(day.id)
            VStack(spacing: 0) {
                Button {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        expandedDays.formSymmetricDifference([day.id])
                    }
                } label: {
                    sessionRow(date, note: isExpanded ? "" : day.notes, seconds: day.durationSeconds, isExpanded: isExpanded)
                }
                // Fades in and out under the finger; the plain style snaps.
                .buttonStyle(TactileButtonStyle(pressedScale: 1))
                .accessibilityValue("\(day.sessions.count) sessions, \(isExpanded ? "expanded" : "collapsed")")

                if isExpanded {
                    VStack(spacing: 0) {
                        ForEach(day.sessions) { session in
                            sessionRow(session.date.formatted(date: .omitted, time: .shortened), note: session.trimmedNote, seconds: session.durationSeconds, isPart: true)
                                .contextMenu { deleteSessionButton(session) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .clipped()
        }
    }

    /// `isExpanded` is for a day that opens; `isPart` for one session inside it.
    private func sessionRow(_ label: String, note: String, seconds: Int, isExpanded: Bool? = nil, isPart: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.caption.weight(isPart ? .regular : .medium))
                .foregroundStyle(isPart ? AnyShapeStyle(secondaryReadabilityColor) : AnyShapeStyle(.primary.opacity(0.88)))
                .monospacedDigit()
                .fixedSize()
            if let isExpanded {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(secondaryReadabilityColor)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            if !note.isEmpty {
                Text("· \(note)")
                    .font(.caption)
                    .foregroundStyle(secondaryReadabilityColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(DurationFormatter.sessionDuration(seconds: seconds))
                .font(.caption.weight(isPart ? .regular : .semibold))
                .foregroundStyle(isPart ? AnyShapeStyle(secondaryReadabilityColor) : AnyShapeStyle(.primary))
                .monospacedDigit()
        }
        .padding(.leading, isPart ? 12 : 0)
        .padding(.vertical, isPart ? 4 : 6)
        .contentShape(Rectangle())
    }

    private func deleteSessionButton(_ session: PlaySession) -> some View {
        Button("Delete Session", systemImage: "trash", role: .destructive) {
            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                modelContext.delete(session)
                game.updatedAt = .now
                try? modelContext.save()
            }
            SharedModelContainer.reloadWidgets()
        }
    }

    private func triggerIGDBRefresh() {
        guard let igdbId = game.igdbId else {
            showingIGDBMatchPicker = true
            return
        }

        let targetGameID = game.id
        refreshTask?.cancel()
        isRefreshingIGDB = true
        igdbFeedbackMessage = nil

        refreshTask = Task { @MainActor in
            defer {
                if game.id == targetGameID {
                    isRefreshingIGDB = false
                }
            }
            do {
                let metadata = try await IGDBClient.shared.fetchGame(id: igdbId)
                guard !Task.isCancelled, game.id == targetGameID else { return }
                applyIGDBRefresh(metadata, banner: "Metadata updated from IGDB")
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, game.id == targetGameID else { return }
                if let urlError = error as? URLError, urlError.code == .cancelled {
                    return
                }
                igdbErrorMessage = error.localizedDescription
            }
        }
    }

    private func applyIGDBRefresh(_ metadata: IGDBGameMetadata, banner: String) {
        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
            game.applyIGDBMetadata(metadata)
            try? modelContext.save()
            igdbFeedbackMessage = banner
        }
        if let coverURL = game.coverURLString {
            CoverImageCache.shared.prefetch(urlStrings: [coverURL])
        }
        SharedModelContainer.reloadWidgets()

        let expectedBanner = banner
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            if igdbFeedbackMessage == expectedBanner {
                withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                    igdbFeedbackMessage = nil
                }
            }
        }
    }
}
