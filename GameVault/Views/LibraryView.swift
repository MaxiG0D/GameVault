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
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedGameID: UUID?
    @State private var statusFilter: GameStatus? = nil
    @State private var sortOption: SortOption = .recent
    @State private var layoutMode: LayoutMode = .grid
    @State private var searchText = ""
    @Namespace private var detailNamespace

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
                    || game.platform.localizedStandardContains(trimmed)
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
            zoomNamespace: detailNamespace,
            usesZoomTransition: true
        ) {
            VStack(spacing: 0) {
                filterStrip(count: displayedGames.count)
                    .padding(.horizontal, isExpandedCanvas ? 24 : 16)
                    .padding(.top, 4)
                    .padding(.bottom, 10)

                Divider()

                if displayedGames.isEmpty {
                    ContentUnavailableView(
                        searchText.isEmpty ? "No Games" : "No Results",
                        systemImage: searchText.isEmpty ? "square.grid.2x2" : "magnifyingglass",
                        description: Text(searchText.isEmpty ? "Add a game to start building your library." : "Try another search or status filter.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.gvBackground)
                } else if layoutMode == .list {
                    listContent(displayedGames)
                        .transition(.opacity)
                } else {
                    gridContent(displayedGames)
                        .transition(.opacity)
                }
            }
            .background(Color.gvBackground)
            .gvTabTitle("Library")
            .searchable(text: $searchText, prompt: "Search games")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    sortAndLayoutMenu
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if isExpandedCanvas {
                        DetailStyleMenuButton(onBeforeSwitch: {
                            withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
                                selectedGameID = nil
                            }
                        })
                    }
                    Button {
                        coordinator.openAddGame(defaultStatus: statusFilter ?? .queued)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Game")
                }
                #else
                ToolbarItemGroup(placement: .primaryAction) {
                    sortAndLayoutMenu

                    DetailStyleMenuButton(onBeforeSwitch: {
                        withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
                            selectedGameID = nil
                        }
                    })

                    Button {
                        coordinator.openAddGame(defaultStatus: statusFilter ?? .queued)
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
        if isExpandedCanvas && coordinator.detailPresentationStyle == .inspector {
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
        isExpandedCanvas
            && coordinator.detailPresentationStyle == .inspector
            && selectedGameID == game.id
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
            if isExpandedCanvas {
                Divider()
                Picker(
                    "Detail Style",
                    selection: Binding(
                        get: { coordinator.detailPresentationStyle },
                        set: { newStyle in
                            guard coordinator.detailPresentationStyle != newStyle else { return }
                            withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
                                selectedGameID = nil
                                coordinator.detailPresentationStyle = newStyle
                            }
                        }
                    )
                ) {
                    ForEach(DetailPresentationStyle.allCases) { style in
                        Label(style.displayName, systemImage: style.systemImage).tag(style)
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
        }
        .accessibilityLabel("Sort and Layout")
    }

    private func filterStrip(count: Int) -> some View {
        HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    filterPill(title: "All", isActive: statusFilter == nil) {
                        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                            statusFilter = nil
                        }
                    }
                    ForEach(GameStatus.allCases) { status in
                        filterPill(title: status.displayName, isActive: statusFilter == status) {
                            withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                                statusFilter = status
                            }
                        }
                    }
                }
            }

            if isExpandedCanvas {
                Text(count == 1 ? "1 game" : "\(count) games")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .fixedSize()
            }
        }
    }

    private func filterPill(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(isActive ? Color.gvBackground : Color.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(isActive ? Color.primary : Color.clear)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isActive ? Color.primary : Color.gvBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func listContent(_ displayedGames: [GameEntry]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(displayedGames) { game in
                    let inspected = isInspected(game)
                    HStack(spacing: 13) {
                        CoverPosterView(title: game.title, urlString: game.coverURLString, width: 48, cornerRadius: 6)
                            .gvMatchedTransitionSource(id: game.id, in: detailNamespace)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(game.title)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text(game.platform.isEmpty ? game.status.displayName : "\(game.platform) · \(game.status.displayName)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(trailingLabel(for: game))
                            .font(.footnote.weight(game.rating != nil ? .semibold : .medium))
                            .foregroundStyle(game.rating != nil ? Color.primary : Color.secondary)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, isExpandedCanvas ? 24 : 20)
                    .background(inspected ? Color.gvSecondaryBackground : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectGame(game.id)
                    }
                    .contextMenu {
                        gameContextMenu(for: game)
                    }

                    if game.id != displayedGames.last?.id {
                        Divider()
                            .padding(.leading, isExpandedCanvas ? 85 : 81)
                    }
                }
            }
            .padding(.bottom, 24)
        }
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
                                badgeText: game.releaseCountdownLabel
                            )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(inspected ? Color.accentColor : Color.clear, lineWidth: 2)
                                        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: inspected)
                                )
                                .gvMatchedTransitionSource(id: game.id, in: detailNamespace)

                            Text(game.title)
                                .font((isExpandedCanvas ? Font.subheadline : Font.footnote).weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            HStack(spacing: 4) {
                                Text(game.status.displayName)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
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
