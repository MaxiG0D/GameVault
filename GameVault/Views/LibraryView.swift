import SwiftData
import SwiftUI

struct LibraryView: View {
    enum SortOption: String, CaseIterable, Identifiable {
        case recent = "Recent"
        case rating = "Rating"
        case playtime = "Playtime"
        case title = "Title"
        var id: String { rawValue }
    }

    enum LayoutMode: String, CaseIterable {
        case list
        case grid
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var searchWaits = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedGameID: UUID?
    @State private var statusFilter: GameStatus? = nil
    @State private var sortOption: SortOption = .recent
    @State private var layoutMode: LayoutMode = .grid
    @State private var searchText = ""

    private var isExpandedCanvas: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var filteredGames: [GameEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = allGames.filter { game in
            if let statusFilter, game.status != statusFilter { return false }
            if !trimmed.isEmpty {
                return game.title.localizedStandardContains(trimmed)
                    || game.developer.localizedStandardContains(trimmed)
                    || game.genres.localizedStandardContains(trimmed)
            }
            return true
        }

        return matches.sorted { lhs, rhs in
            switch sortOption {
            case .recent:
                return lhs.heroSortDate > rhs.heroSortDate
            case .rating:
                let l = lhs.rating ?? -1
                let r = rhs.rating ?? -1
                if l != r { return l > r }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case .playtime:
                if lhs.totalPlaytimeSeconds != rhs.totalPlaytimeSeconds {
                    return lhs.totalPlaytimeSeconds > rhs.totalPlaytimeSeconds
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case .title:
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    var body: some View {
        let displayedGames = filteredGames

        AdaptiveCanvasBrowser(
            selectedGameID: $selectedGameID,
            allGames: allGames,
            hasSearchField: true
        ) {
            VStack(spacing: 0) {
                filterStrip(count: displayedGames.count)
                    .gvHeaderRow()
                    .padding(.horizontal, isExpandedCanvas ? 20 : 16)
                    .padding(.top, GVHeaderRow.topInset)
                    .padding(.bottom, 10)

                GVHairline()

                if displayedGames.isEmpty {
                    ContentUnavailableView(
                        searchText.isEmpty ? "No Games" : "No Results",
                        systemImage: searchText.isEmpty ? "square.grid.2x2" : "magnifyingglass",
                        description: Text(searchText.isEmpty ? "Add a game to start building your library." : "Try another search or status filter.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.gvBackground)
                } else {
                    ScrollViewReader { proxy in
                        Group {
                            if layoutMode == .list {
                                listContent(displayedGames)
                                    .transition(.opacity)
                            } else {
                                gridContent(displayedGames)
                                    .transition(.opacity)
                            }
                        }
                        .gvScrollsToLanding(proxy)
                    }
                }
            }
            .background(Color.gvBackground)
            .onChange(of: coordinator.landingGameID, initial: true) { _, _ in revealLandingGame() }
            .gvTabTitle("Library")
            .toolbar {
                #if os(iOS)
                libraryToolbarItems
                #else
                ToolbarItemGroup(placement: .primaryAction) {
                    sortAndLayoutMenu

                    Button {
                        coordinator.openAddGame(defaultStatus: statusFilter ?? .queued)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Game")
                }
                #endif
            }
            #if os(iOS)
            // The search field arrives after the buttons. Set up together, unfolding the Duo drops the buttons.
            .background {
                if !isExpandedCanvas || !searchWaits {
                    Color.clear
                        // The closed Duo hides an automatically placed search field.
                        .searchable(text: $searchText, placement: isExpandedCanvas ? .automatic : .navigationBarDrawer(displayMode: .always), prompt: "Search games")
                }
            }
            .task(id: isExpandedCanvas) {
                // Only an unfold waits. Opening the Library shows the field at once.
                if !isExpandedCanvas {
                    searchWaits = true
                } else if searchWaits {
                    try? await Task.sleep(for: .milliseconds(500))
                    searchWaits = false
                }
            }
            #else
            .searchable(text: $searchText, prompt: "Search games")
            #endif
        }
    }

    #if os(iOS)
    @ToolbarContentBuilder
    private var libraryToolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            sortAndLayoutMenu
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                coordinator.openAddGame(defaultStatus: statusFilter ?? .queued)
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Add Game")
        }
    }
    #endif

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

    private var sortAndLayoutMenu: some View {
        Menu {
            Picker("Sort By", selection: $sortOption) {
                ForEach(SortOption.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            Divider()
            Button {
                withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                    layoutMode = layoutMode == .list ? .grid : .list
                }
            } label: {
                Label(
                    layoutMode == .list ? "Poster Grid" : "List View",
                    systemImage: layoutMode == .list ? "square.grid.2x2" : "list.bullet"
                )
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
        }
        .accessibilityLabel("Sort and Layout")
    }

    private func filterStrip(count: Int) -> some View {
        let countLabel = count == 1 ? "1 game" : "\(count) games"
        let summaryLabel = sortOption == .recent ? countLabel : "\(countLabel) · By \(sortOption.rawValue)"

        return HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    filterPill(title: "All", isActive: statusFilter == nil, activeTint: nil) {
                        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                            statusFilter = nil
                        }
                    }
                    ForEach(GameStatus.allCases) { status in
                        filterPill(title: status.displayName, isActive: statusFilter == status, activeTint: status.solidFillColor) {
                            withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                                statusFilter = status
                            }
                        }
                    }
                }
            }

            if isExpandedCanvas {
                Text(summaryLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .fixedSize()
            }
        }
    }

    private func filterPill(title: String, isActive: Bool, activeTint: Color?, action: @escaping () -> Void) -> some View {
        let activeFill = activeTint ?? Color.primary
        let activeForeground = activeTint == nil ? Color.gvBackground : Color.white

        return Button(action: action) {
            Text(title)
                .font(.footnote.weight(isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? activeForeground : Color.secondary)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isActive ? activeFill : Color.gvCardBackground)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isActive ? activeFill : Color.gvBorder, lineWidth: 0.75)
                )
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
    }

    @ViewBuilder
    private func listContent(_ displayedGames: [GameEntry]) -> some View {
        if isExpandedCanvas {
            ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(displayedGames) { game in
                            let inspected = isInspected(game)
                            GVHoverReader { isHovered in
                                HStack(spacing: 13) {
                                    CoverPosterView(
                                        title: game.title,
                                        urlString: game.coverURLString,
                                        width: 48,
                                        cornerRadius: 7,
                                        elevation: .subtle
                                    )
                                    .gvGrowSource(game.id, .cover)
                                    .gvLanding(game.id)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(game.title)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        HStack(spacing: 5) {
                                            if statusFilter == nil {
                                                Circle()
                                                    .fill(game.status.tintColor)
                                                    .frame(width: 5.5, height: 5.5)
                                            }
                                            Text(listSubtitle(for: game))
                                                .font(.footnote)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    Text(trailingLabel(for: game))
                                        .font(.footnote.weight(game.rating != nil ? .semibold : .medium))
                                        .foregroundStyle(game.rating != nil ? Color.primary : Color.secondary)
                                        .monospacedDigit()
                                        .fixedSize()
                                }
                                .padding(.vertical, 11)
                                .padding(.horizontal, 18)
                                .background(
                                    inspected
                                        ? Color.gvSecondaryBackground
                                        : (isHovered ? Color.gvSecondaryBackground.opacity(0.55) : Color.clear)
                                )
                                .animation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion), value: isHovered)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectGame(game.id)
                                }
                                .contextMenu {
                                    gameContextMenu(for: game)
                                }
                            }

                            if game.id != displayedGames.last?.id {
                                GVHairline()
                                    .padding(.leading, 18 + 48 + 13)
                            }
                        }
                    }
                    .background(
                        Color.gvCardBackground,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.gvBorder, lineWidth: 0.5)
                    )
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.24 : 0.055),
                        radius: 8,
                        x: 0,
                        y: 2
                    )
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .frame(maxWidth: 860, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
        } else {
            let horizontalPadding: CGFloat = 16
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(displayedGames) { game in
                        let inspected = isInspected(game)
                        HStack(spacing: 13) {
                            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 48, cornerRadius: 6)
                                .gvGrowSource(game.id, .cover, zoomCorner: 6)
                                .gvLanding(game.id)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(game.title)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                HStack(spacing: 5) {
                                    if statusFilter == nil {
                                        Circle()
                                            .fill(game.status.tintColor)
                                            .frame(width: 5.5, height: 5.5)
                                    }
                                    Text(listSubtitle(for: game))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(trailingLabel(for: game))
                                .font(.footnote.weight(game.rating != nil ? .semibold : .medium))
                                .foregroundStyle(game.rating != nil ? Color.primary : Color.secondary)
                                .monospacedDigit()
                                .fixedSize()
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, horizontalPadding)
                        .background(inspected ? Color.gvSecondaryBackground : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectGame(game.id)
                        }
                        .contextMenu {
                            gameContextMenu(for: game)
                        }

                        if game.id != displayedGames.last?.id {
                            GVHairline()
                                .padding(.leading, horizontalPadding + 48 + 13)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }

    private func listSubtitle(for game: GameEntry) -> String {
        if statusFilter != nil {
            return game.releaseYear.map(String.init) ?? game.status.displayName
        }
        return game.status.displayName
    }

    /// Clears whatever would hide a game that was just added.
    private func revealLandingGame() {
        guard let id = coordinator.landingGameID, let game = allGames.first(where: { $0.id == id }) else { return }
        if statusFilter != nil && statusFilter != game.status {
            statusFilter = nil
        }
        searchText = ""
    }

    private func gridContent(_ displayedGames: [GameEntry]) -> some View {
        let minWidth: CGFloat = isExpandedCanvas ? 146 : 106
        let maxWidth: CGFloat = isExpandedCanvas ? 196 : 140
        let colSpacing: CGFloat = isExpandedCanvas ? 16 : 12
        let rowSpacing: CGFloat = isExpandedCanvas ? 22 : 16

        return ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: minWidth, maximum: maxWidth), spacing: colSpacing, alignment: .top)],
                spacing: rowSpacing
            ) {
                ForEach(displayedGames) { game in
                    let inspected = isInspected(game)
                    Button {
                        selectGame(game.id)
                    } label: {
                        VStack(alignment: .leading, spacing: isExpandedCanvas ? 7 : 6) {
                            CoverPosterView(
                                title: game.title,
                                urlString: game.coverURLString,
                                cornerRadius: 10,
                                badgeText: game.releaseCountdownLabel,
                                elevation: .subtle
                            )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(inspected ? Color.accentColor : Color.clear, lineWidth: 2)
                                        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: inspected)
                                )
                                .gvGrowSource(game.id, .cover, zoomCorner: 10)
                                .gvLanding(game.id)

                            Text(game.title)
                                .font((isExpandedCanvas ? Font.subheadline : Font.footnote).weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            HStack(spacing: 4) {
                                if statusFilter == nil {
                                    Circle()
                                        .fill(game.status.tintColor)
                                        .frame(width: 5.5, height: 5.5)
                                    Text(game.status.displayName)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                } else {
                                    Text(gridFilteredCaption(for: game))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                gridTrailingMetric(for: game)
                            }
                            .font(.caption)
                        }
                    }
                    .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                    .contextMenu {
                        gameContextMenu(for: game)
                    }
                }
            }
            .padding(.horizontal, isExpandedCanvas ? 20 : 16)
            .padding(.vertical, isExpandedCanvas ? 18 : 16)
        }
    }

    private func gridFilteredCaption(for game: GameEntry) -> String {
        if let year = game.releaseYear { return String(year) }
        return game.status.displayName
    }

    @ViewBuilder
    private func gridTrailingMetric(for game: GameEntry) -> some View {
        if let rating = game.rating {
            HStack(spacing: 2) {
                Image(systemName: "star.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.gvStar)
                Text("\(rating)")
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
            }
        } else {
            Text(trailingLabel(for: game))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    @ViewBuilder
    private func gameContextMenu(for game: GameEntry) -> some View {
        Button("Log Session…", systemImage: "clock") {
            coordinator.openLogSession(for: game.id)
        }
        Button("Edit Details", systemImage: "pencil") {
            coordinator.editingGameID = game.id
        }
        Divider()
        ForEach(GameStatus.allCases) { status in
            if status != game.status {
                Button("Move to \(status.displayName)", systemImage: status.systemImage) {
                    let nextOrder = (allGames.filter { $0.status == .queued }.map(\.queueOrder).max() ?? -1) + 1
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        game.transitionStatus(to: status, nextQueueOrder: nextOrder)
                        try? modelContext.save()
                    }
                    SharedModelContainer.reloadWidgets()
                }
            }
        }
    }

    private func trailingLabel(for game: GameEntry) -> String {
        if let rating = game.rating {
            return "\(rating)/10"
        }
        if game.totalPlaytimeSeconds > 0 {
            return DurationFormatter.hoursShort(seconds: game.totalPlaytimeSeconds)
        }
        if game.isUnreleased {
            return DurationFormatter.releaseMonthYear(from: game.releaseDate)
        }
        if let ttb = game.effectiveTTBSeconds {
            return DurationFormatter.estimatedHours(seconds: ttb)
        }
        return "—"
    }
}
