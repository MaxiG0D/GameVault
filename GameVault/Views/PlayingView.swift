import SwiftData
import SwiftUI

struct PlayingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedGameID: UUID?

    private var isExpandedCanvas: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var playingGames: [GameEntry] {
        allGames
            .filter { $0.status == .playing }
            .sorted { $0.heroSortDate > $1.heroSortDate }
    }

    private var totalQueuedCount: Int {
        allGames.filter { $0.status == .queued }.count
    }

    private var upNextGames: [GameEntry] {
        Array(
            (allGames.readyQueue() + allGames.comingSoonQueue())
                .prefix(isExpandedCanvas ? 6 : 3)
        )
    }

    private var recentlyFinishedGames: [GameEntry] {
        Array(
            allGames
                .filter { $0.status == .completed }
                .sorted {
                    ($0.finishedAt ?? $0.lastPlayedAt ?? $0.updatedAt)
                        > ($1.finishedAt ?? $1.lastPlayedAt ?? $1.updatedAt)
                }
                .prefix(isExpandedCanvas ? 6 : 3)
        )
    }

    var body: some View {
        AdaptiveCanvasBrowser(
            selectedGameID: $selectedGameID,
            allGames: allGames
        ) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let hero = playingGames.first {
                        HeroGameSection(
                            game: hero,
                            isSelected: isInspected(hero),
                            isExpandedLayout: isExpandedCanvas,
                            onSelect: { selectGame(hero.id) },
                            onQuickLog: { seconds in quickLog(seconds, for: hero) },
                            onOpenLogSheet: { coordinator.openLogSession(for: hero.id) }
                        )
                        .id(hero.id)
                        .padding(.horizontal, isExpandedCanvas ? 0 : 10)
                        .padding(.bottom, isExpandedCanvas ? 0 : 6)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .top)),
                            removal: .opacity
                        ))

                        let others = Array(playingGames.dropFirst())
                        if !others.isEmpty {
                            if isExpandedCanvas {
                                alsoPlayingGridSection(others)
                            } else {
                                GVHairline()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)

                                ForEach(others) { game in
                                    CompactPlayingRow(
                                        game: game,
                                        isSelected: isInspected(game),
                                        onSelect: { selectGame(game.id) },
                                        onQuickLog: { seconds in quickLog(seconds, for: game) },
                                        onOpenLogSheet: { coordinator.openLogSession(for: game.id) }
                                    )
                                    .id(game.id)
                                    .transition(.opacity)

                                    if game.id != others.last?.id {
                                        GVHairline()
                                            .padding(.leading, 70)
                                            .padding(.trailing, 10)
                                    }
                                }
                            }
                        }
                    } else {
                        emptyState
                            .padding(.horizontal, isExpandedCanvas ? 0 : 10)
                    }

                    if !upNextGames.isEmpty {
                        if !playingGames.isEmpty {
                            if isExpandedCanvas {
                                Color.clear.frame(height: 36)
                            } else {
                                GVHairline()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 16)
                            }
                        }
                        upNextSection
                            .padding(.horizontal, isExpandedCanvas ? 0 : 10)
                    }

                    if !recentlyFinishedGames.isEmpty {
                        if !playingGames.isEmpty || !upNextGames.isEmpty {
                            if isExpandedCanvas {
                                Color.clear.frame(height: 36)
                            } else {
                                GVHairline()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 16)
                            }
                        }
                        recentlyFinishedSection
                            .padding(.horizontal, isExpandedCanvas ? 0 : 10)
                    }
                }
                .padding(.horizontal, isExpandedCanvas ? 28 : 10)
                .padding(.top, GVHeaderRow.topInset)
                .padding(.bottom, 36)
                .frame(maxWidth: isExpandedCanvas ? 1080 : .infinity, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .gvToolbarFade()
            .background { CanvasCoverWash(urlString: playingGames.first?.coverURLString) }
            .gvTabTitle("Playing")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        coordinator.showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        coordinator.openAddGame(defaultStatus: .playing)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Game")
                }
                #else
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        coordinator.openAddGame(defaultStatus: .playing)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Game")
                }
                #endif
            }
        }
    }

    private func selectGame(_ id: UUID) {
        if isExpandedCanvas {
            let isOpeningOrClosing = selectedGameID == nil || selectedGameID == id
            let anim = isOpeningOrClosing ? Motion.panel : Motion.fade
            withAnimation(Motion.resolve(anim, reduceMotion: reduceMotion)) {
                selectedGameID = (selectedGameID == id) ? nil : id
            }
        } else {
            selectedGameID = id
        }
    }

    private func isInspected(_ game: GameEntry) -> Bool {
        false
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "play.circle")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text("Nothing in progress")
                .font(.headline)
            Text("Start a game from your Queue or add one manually.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("Add Game") {
                    coordinator.openAddGame(defaultStatus: .playing)
                }
                .buttonStyle(.bordered)
                if !upNextGames.isEmpty {
                    Button("Browse Queue") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            coordinator.selectedTab = .queue
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .font(.subheadline.weight(.medium))
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func alsoPlayingGridSection(_ games: [GameEntry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Also Playing")
                .font(.headline)
                .foregroundStyle(.primary)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 320, maximum: 520), spacing: 14, alignment: .top)],
                spacing: 14
            ) {
                ForEach(games) { game in
                    AlsoPlayingCard(
                        game: game,
                        isSelected: isInspected(game),
                        onSelect: { selectGame(game.id) },
                        onQuickLog: { seconds in quickLog(seconds, for: game) },
                        onOpenLogSheet: { coordinator.openLogSession(for: game.id) }
                    )
                    .id(game.id)
                    .transition(.opacity)
                }
            }
        }
        .padding(.top, 24)
    }

    private var upNextSection: some View {
        let columns: [GridItem] = isExpandedCanvas
            ? [GridItem(.adaptive(minimum: 146, maximum: 196), spacing: 16, alignment: .top)]
            : Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3)

        return VStack(alignment: .leading, spacing: isExpandedCanvas ? 14 : 11) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Up Next")
                    .font(isExpandedCanvas ? .title3.weight(.bold) : .headline)
                if isExpandedCanvas && totalQueuedCount > 0 {
                    Text("\(totalQueuedCount) in queue")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Button("Queue") {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        coordinator.selectedTab = .queue
                    }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
            }

            LazyVGrid(columns: columns, spacing: isExpandedCanvas ? 20 : 12) {
                ForEach(upNextGames) { game in
                    let inspected = isInspected(game)
                    Button {
                        selectGame(game.id)
                    } label: {
                        VStack(alignment: .leading, spacing: isExpandedCanvas ? 7 : 5) {
                            CoverPosterView(
                                title: game.title,
                                urlString: game.coverURLString,
                                cornerRadius: isExpandedCanvas ? 10 : 8,
                                badgeText: game.releaseCountdownLabel,
                                elevation: .subtle
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: isExpandedCanvas ? 10 : 8, style: .continuous)
                                    .strokeBorder(inspected ? Color.accentColor : Color.clear, lineWidth: 2)
                                    .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: inspected)
                            )
                            .gvGrowSource(game.id, .cover, zoomCorner: 8)

                            Text(game.title)
                                .font((isExpandedCanvas ? Font.subheadline : Font.caption).weight(isExpandedCanvas ? .semibold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Text(queueMetaLabel(for: game))
                                .font(isExpandedCanvas ? .caption : .caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                    .contextMenu {
                        Button("Start Playing", systemImage: "play.fill") {
                            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                                game.transitionStatus(to: .playing, nextQueueOrder: 0)
                                try? modelContext.save()
                            }
                            SharedModelContainer.reloadWidgets()
                        }
                        Button("Log Session…", systemImage: "clock") {
                            coordinator.openLogSession(for: game.id)
                        }
                        Button("Edit Details", systemImage: "pencil") {
                            coordinator.editingGameID = game.id
                        }
                    }
                }
            }
        }
        .padding(.top, playingGames.isEmpty ? 18 : 0)
    }

    private var recentlyFinishedSection: some View {
        let columns: [GridItem] = isExpandedCanvas
            ? [GridItem(.adaptive(minimum: 146, maximum: 196), spacing: 16, alignment: .top)]
            : Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3)

        return VStack(alignment: .leading, spacing: isExpandedCanvas ? 14 : 11) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recently Finished")
                    .font(isExpandedCanvas ? .title3.weight(.bold) : .headline)
                Spacer()
                Button("Timeline") {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        coordinator.selectedTab = .timeline
                    }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
            }

            LazyVGrid(columns: columns, spacing: isExpandedCanvas ? 20 : 12) {
                ForEach(recentlyFinishedGames) { game in
                    let inspected = isInspected(game)
                    Button {
                        selectGame(game.id)
                    } label: {
                        VStack(alignment: .leading, spacing: isExpandedCanvas ? 7 : 5) {
                            CoverPosterView(
                                title: game.title,
                                urlString: game.coverURLString,
                                cornerRadius: isExpandedCanvas ? 10 : 8,
                                elevation: .subtle
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: isExpandedCanvas ? 10 : 8, style: .continuous)
                                    .strokeBorder(inspected ? Color.accentColor : Color.clear, lineWidth: 2)
                                    .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: inspected)
                            )
                            .gvGrowSource(game.id, .cover, zoomCorner: 8)

                            Text(game.title)
                                .font((isExpandedCanvas ? Font.subheadline : Font.caption).weight(isExpandedCanvas ? .semibold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            HStack(spacing: 4) {
                                Text(finishedMetaLabel(for: game))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if let rating = game.rating {
                                    HStack(spacing: 2) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: isExpandedCanvas ? 9 : 8))
                                            .foregroundStyle(Color.gvStar)
                                        Text("\(rating)")
                                            .fontWeight(.semibold)
                                            .foregroundStyle(.primary)
                                            .monospacedDigit()
                                    }
                                }
                            }
                            .font(isExpandedCanvas ? .caption : .caption2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                }
            }
        }
    }

    private func queueMetaLabel(for game: GameEntry) -> String {
        if game.isUnreleased {
            return DurationFormatter.releaseMonthYear(from: game.releaseDate)
        }
        if let ttb = game.effectiveTTBSeconds {
            return DurationFormatter.estimatedHours(seconds: ttb)
        }
        return "Queued"
    }

    private func finishedMetaLabel(for game: GameEntry) -> String {
        if let finishedAt = game.finishedAt {
            return finishedAt.formatted(.dateTime.month(.abbreviated).year())
        }
        if game.totalPlaytimeSeconds > 0 {
            return DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)
        }
        return "Completed"
    }

    private func quickLog(_ seconds: Int, for game: GameEntry) {
        withAnimation(Motion.resolve(Motion.heroPromote, reduceMotion: reduceMotion)) {
            game.logSession(durationSeconds: seconds, in: modelContext)
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }
}

private struct HeroGameSection: View {
    let game: GameEntry
    let isSelected: Bool
    let isExpandedLayout: Bool
    let onSelect: () -> Void
    let onQuickLog: (Int) -> Void
    let onOpenLogSheet: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppCoordinator.self) private var coordinator
    @State private var loadedImage: PlatformImage?
    @State private var loadedURLString: String?

    private var heroImage: PlatformImage? {
        guard let urlString = game.coverURLString, !urlString.isEmpty else { return nil }
        if let memoryHit = CoverImageCache.shared.memoryCachedImage(for: urlString) {
            return memoryHit
        }
        return loadedURLString == urlString ? loadedImage : nil
    }

    private var usesArtCard: Bool {
        coordinator.coverBackdropStyle != .off && heroImage != nil
    }

    var body: some View {
        let cornerRadius: CGFloat = isExpandedLayout ? 16 : 14
        let cardContent = Group {
            if isExpandedLayout {
                expandedContent
            } else {
                compactContent
            }
        }

        return cardContent
            .padding(isExpandedLayout ? 22 : 14)
            .background {
                if usesArtCard, let image = heroImage {
                    GeometryReader { proxy in
                        if proxy.size.width > 0, proxy.size.height > 0 {
                            ZStack(alignment: .top) {
                                Image(platformImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: proxy.size.width + 16, height: proxy.size.height + 16, alignment: .top)
                                    .offset(y: -proxy.size.height * 0.08)
                                    // Light blur on wide banners: the cover's art and logo stay recognizable by choice.
                                    .blur(radius: isExpandedLayout ? 6 : 3, opaque: isExpandedLayout)
                                    .saturation(isExpandedLayout ? 1.35 : 1.18)
                                    .frame(width: proxy.size.width, height: proxy.size.height)
                                    .clipped()
                                    .drawingGroup()

                                LinearGradient(
                                    stops: [
                                        .init(
                                            color: Color(red: 0.05, green: 0.05, blue: 0.07)
                                                .opacity(isExpandedLayout ? 0.26 : 0.24),
                                            location: 0
                                        ),
                                        .init(
                                            color: Color(red: 0.05, green: 0.05, blue: 0.07)
                                                .opacity(isExpandedLayout ? 0.64 : 0.62),
                                            location: 1
                                        )
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            }
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                        }
                    }
                    .allowsHitTesting(false)
                } else {
                    Color.gvCardBackground
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : (usesArtCard ? Color.white.opacity(0.16) : Color.gvBorder),
                        lineWidth: isSelected ? 2 : 0.5
                    )
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.30 : (usesArtCard ? 0.14 : 0.06)),
                radius: usesArtCard ? (isExpandedLayout ? 10 : 8) : 5,
                x: 0,
                y: usesArtCard ? (isExpandedLayout ? 4 : 3) : 2
            )
            .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: isSelected)
            .gvGrowSource(game.id, .card, zoomCorner: cornerRadius, isArt: isExpandedLayout && usesArtCard)
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelect)
            .task(id: game.coverURLString) {
                guard let urlString = game.coverURLString, !urlString.isEmpty else {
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

    private var expandedContent: some View {
        HStack(alignment: .center, spacing: 22) {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: 124,
                cornerRadius: 11,
                elevation: .hero
            )
            .gvGrowSource(game.id, .cover)
            .gvLanding(game.id)
            .onTapGesture(perform: onSelect)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(usesArtCard ? GameStatus.playing.bannerDotColor : GameStatus.playing.tintColor)
                        .frame(width: 6, height: 6)
                    Text("Now Playing")
                    Text("· \(DurationFormatter.relativeLastPlayed(from: game.lastPlayedAt))")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(usesArtCard ? Color.white.opacity(0.84) : Color.secondary)
                .padding(.bottom, 6)

                Text(game.title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(usesArtCard ? Color.white : Color.primary)
                    .shadow(color: usesArtCard ? .black.opacity(0.42) : .clear, radius: 6, x: 0, y: 1)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .onTapGesture(perform: onSelect)

                if !game.byline.isEmpty {
                    Text(game.byline)
                        .font(.subheadline)
                        .foregroundStyle(usesArtCard ? Color.white.opacity(0.84) : Color.secondary)
                        .padding(.top, 3)
                        .lineLimit(1)
                }

                HStack(alignment: .firstTextBaseline) {
                    Text("\(DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)) played")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(usesArtCard ? Color.white : Color.primary)
                        .monospacedDigit()
                        .contentTransition(.numericText())

                    Spacer()

                    if let ttb = game.effectiveTTBSeconds, let pct = game.progressFraction {
                        Text("\(DurationFormatter.estimatedHours(seconds: ttb)) · \(Int((pct * 100).rounded()))%")
                            .font(.subheadline)
                            .foregroundStyle(usesArtCard ? Color.white.opacity(0.86) : Color.secondary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                .padding(.top, 14)

                if let fraction = game.progressFraction {
                    Group {
                        if usesArtCard {
                            GeometryReader { proxy in
                                let clamped = min(1.0, max(0.0, fraction))
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.white.opacity(0.26))
                                    Capsule()
                                        .fill(GameStatus.playing.bannerDotColor)
                                        .frame(width: proxy.size.width * clamped)
                                        .animation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion), value: clamped)
                                }
                            }
                            .frame(height: 4)
                        } else {
                            ThinProgressBar(fraction: fraction, height: 4, tint: GameStatus.playing.tintColor)
                        }
                    }
                    .padding(.top, 6)
                }

                ViewThatFits(in: .horizontal) {
                    expandedButtons(logLabel: "Log Session…")
                    expandedButtons(logLabel: "Log")
                    expandedButtons(logLabel: "Log", showsDetailsLabel: false, spacing: 6, sidePadding: 10)
                }
                .padding(.top, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func expandedButtons(
        logLabel: String,
        showsDetailsLabel: Bool = true,
        spacing: CGFloat = 8,
        sidePadding: CGFloat = 14
    ) -> some View {
        HStack(spacing: spacing) {
            heroQuickButton(label: "+30m", seconds: 30 * 60, isExpanded: true, sidePadding: sidePadding)
            heroQuickButton(label: "+1h", seconds: 60 * 60, isExpanded: true, sidePadding: sidePadding)

            Button(action: onOpenLogSheet) {
                Text(logLabel)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(usesArtCard ? Color.white : Color.accentColor)
                    .padding(.horizontal, sidePadding)
                    .padding(.vertical, 8)
                    .background(
                        usesArtCard
                            ? GameStatus.playing.solidFillColor
                            : Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                usesArtCard ? Color.white.opacity(0.24) : Color.accentColor.opacity(0.28),
                                lineWidth: 0.5
                            )
                    )
            }
            .buttonStyle(TactileButtonStyle())
            .accessibilityLabel("Log Session")
            .layoutPriority(1)

            Spacer(minLength: 0)
                .layoutPriority(-1)

            Button(action: onSelect) {
                HStack(spacing: 4) {
                    if showsDetailsLabel {
                        Text("Details")
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(usesArtCard ? Color.white : Color.primary)
                .padding(.horizontal, showsDetailsLabel ? sidePadding - 1 : 0)
                .padding(.vertical, showsDetailsLabel ? 8 : 0)
                .frame(width: showsDetailsLabel ? nil : 30, height: showsDetailsLabel ? nil : 30)
                .background(
                    usesArtCard ? Color.white.opacity(0.18) : Color.gvSecondaryBackground,
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            usesArtCard ? Color.white.opacity(0.30) : Color.gvBorder,
                            lineWidth: 0.5
                        )
                )
            }
            .buttonStyle(TactileButtonStyle())
            .accessibilityLabel("Details")
        }
    }

    private var compactContent: some View {
        HStack(alignment: .top, spacing: 15) {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: 92,
                cornerRadius: 9,
                elevation: .hero
            )
            .gvLanding(game.id)
            .onTapGesture(perform: onSelect)

            VStack(alignment: .leading, spacing: 0) {
                Text(DurationFormatter.relativeLastPlayed(from: game.lastPlayedAt))
                    .font(.caption)
                    .foregroundStyle(usesArtCard ? Color.white.opacity(0.80) : Color.secondary)
                    .padding(.bottom, 2)

                Text(game.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(usesArtCard ? Color.white : Color.primary)
                    .shadow(color: usesArtCard ? .black.opacity(0.42) : .clear, radius: 5, x: 0, y: 1)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .onTapGesture(perform: onSelect)

                HStack(alignment: .firstTextBaseline) {
                    Text(DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(usesArtCard ? Color.white : Color.primary)
                        .monospacedDigit()
                        .contentTransition(.numericText())

                    Spacer()

                    if let ttb = game.effectiveTTBSeconds, let pct = game.progressFraction {
                        Text("\(DurationFormatter.estimatedHours(seconds: ttb)) · \(Int((pct * 100).rounded()))%")
                            .font(.caption)
                            .foregroundStyle(usesArtCard ? Color.white.opacity(0.84) : Color.secondary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                .padding(.top, 9)
                .padding(.bottom, 5)

                if let fraction = game.progressFraction {
                    if usesArtCard {
                        GeometryReader { proxy in
                            let clamped = min(1.0, max(0.0, fraction))
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.28))
                                Capsule()
                                    .fill(GameStatus.playing.bannerDotColor)
                                    .frame(width: proxy.size.width * clamped)
                                    .animation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion), value: clamped)
                            }
                        }
                        .frame(height: 3)
                    } else {
                        ThinProgressBar(fraction: fraction, height: 3, tint: GameStatus.playing.tintColor)
                    }
                }

                HStack(spacing: 6) {
                    heroQuickButton(label: "+30m", seconds: 30 * 60, isExpanded: false)
                    heroQuickButton(label: "+1h", seconds: 60 * 60, isExpanded: false)

                    Button(action: onOpenLogSheet) {
                        Text("Log")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(usesArtCard ? Color.white : Color.accentColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7.5)
                            .background(
                                usesArtCard
                                    ? GameStatus.playing.solidFillColor
                                    : Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        usesArtCard ? Color.white.opacity(0.24) : Color.accentColor.opacity(0.28),
                                        lineWidth: 0.5
                                    )
                            )
                    }
                    .buttonStyle(TactileButtonStyle())
                }
                .padding(.top, 11)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heroQuickButton(label: String, seconds: Int, isExpanded: Bool, sidePadding: CGFloat = 12) -> some View {
        Button {
            onQuickLog(seconds)
        } label: {
            Text(label)
                .font(isExpanded ? .subheadline.weight(.semibold) : .footnote.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(usesArtCard ? Color.white : Color.primary)
                .padding(.horizontal, sidePadding)
                .padding(.vertical, isExpanded ? 8 : 7.5)
                .background(
                    usesArtCard ? Color.white.opacity(0.20) : Color.gvSecondaryBackground,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            usesArtCard ? Color.white.opacity(0.32) : Color.gvBorder,
                            lineWidth: 0.5
                        )
                )
        }
        .buttonStyle(TactileButtonStyle())
    }
}

private struct AlsoPlayingCard: View {
    let game: GameEntry
    let isSelected: Bool
    let onSelect: () -> Void
    let onQuickLog: (Int) -> Void
    let onOpenLogSheet: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 14) {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: 54,
                cornerRadius: 7,
                elevation: .subtle
            )
            .gvGrowSource(game.id, .cover)
            .gvLanding(game.id)

            VStack(alignment: .leading, spacing: 3) {
                Text(game.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let fraction = game.progressFraction {
                        ThinProgressBar(fraction: fraction, height: 3, tint: GameStatus.playing.tintColor)
                    }
                    Text(hoursLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .fixedSize()
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onQuickLog(30 * 60)
            } label: {
                Text("+30m")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.gvSecondaryBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                    )
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.94))
            .accessibilityLabel("Log 30 minutes for \(game.title)")
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.gvCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.gvBorder, lineWidth: isSelected ? 2 : 0.5)
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.24 : 0.05),
            radius: 6,
            x: 0,
            y: 2
        )
        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: isSelected)
        .gvGrowSource(game.id, .card)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("Log +30m", systemImage: "plus") {
                onQuickLog(30 * 60)
            }
            Button("Log +1h", systemImage: "plus") {
                onQuickLog(60 * 60)
            }
            Divider()
            Button("Log Session…", systemImage: "clock", action: onOpenLogSheet)
        }
    }

    private var subtitle: String {
        DurationFormatter.relativeCompact(from: game.lastPlayedAt)
    }

    private var hoursLabel: String {
        let played = DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)
        if let ttb = game.effectiveTTBSeconds {
            return "\(played) / \(DurationFormatter.hoursCompact(seconds: ttb))"
        }
        return played
    }
}

private struct CompactPlayingRow: View {
    let game: GameEntry
    let isSelected: Bool
    let onSelect: () -> Void
    let onQuickLog: (Int) -> Void
    let onOpenLogSheet: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 48, cornerRadius: 6)
                // The row is a clear strip, so its page grows out of the cover, which stays solid on the way.
                .gvGrowSource(game.id, .cover, zoomCorner: 6)

            VStack(alignment: .leading, spacing: 3) {
                Text(game.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let fraction = game.progressFraction {
                        ThinProgressBar(fraction: fraction, height: 2.5, tint: GameStatus.playing.tintColor)
                    }
                    Text(hoursLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .fixedSize()
                }
                .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onQuickLog(30 * 60)
            } label: {
                Text("+30m")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.gvCardBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                    )
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.94))
            .accessibilityLabel("Log 30 minutes for \(game.title)")
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .background(isSelected ? Color.gvSecondaryBackground : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: isSelected)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("Log +30m", systemImage: "plus") {
                onQuickLog(30 * 60)
            }
            Button("Log +1h", systemImage: "plus") {
                onQuickLog(60 * 60)
            }
            Divider()
            Button("Log Session…", systemImage: "clock", action: onOpenLogSheet)
        }
    }

    private var subtitle: String {
        DurationFormatter.relativeCompact(from: game.lastPlayedAt)
    }

    private var hoursLabel: String {
        let played = DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)
        if let ttb = game.effectiveTTBSeconds {
            return "\(played) / \(DurationFormatter.hoursCompact(seconds: ttb))"
        }
        return played
    }
}
