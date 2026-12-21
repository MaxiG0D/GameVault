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
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var statusFilter: GameStatus? = nil
    @State private var sortOption: SortOption = .recent
    @State private var layoutMode: LayoutMode = .list
    @State private var searchText = ""

    private var filteredGames: [GameEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches = allGames.filter { game in
            if let statusFilter, game.status != statusFilter { return false }
            if !trimmed.isEmpty {
                let haystack = "\(game.title) \(game.platform) \(game.developer) \(game.genres)".lowercased()
                return haystack.contains(trimmed)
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
        @Bindable var coordinator = coordinator

        AdaptiveGameSplit(selectedGameID: $coordinator.selectedGameID, allGames: allGames) {
            VStack(spacing: 0) {
                filterStrip
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 10)

                Divider()

                if filteredGames.isEmpty {
                    ContentUnavailableView(
                        searchText.isEmpty ? "No Games" : "No Results",
                        systemImage: searchText.isEmpty ? "square.grid.2x2" : "magnifyingglass",
                        description: Text(searchText.isEmpty ? "Add a game to start building your library." : "Try another search or status filter.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.gvBackground)
                } else if layoutMode == .list {
                    listContent
                } else {
                    gridContent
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
                ToolbarItem(placement: .primaryAction) {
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

    private var sortAndLayoutMenu: some View {
        Menu {
            Picker("Sort By", selection: $sortOption) {
                ForEach(SortOption.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            Divider()
            Button {
                withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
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

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterPill(title: "All", isActive: statusFilter == nil) {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        statusFilter = nil
                    }
                }
                ForEach(GameStatus.allCases) { status in
                    filterPill(title: status.displayName, isActive: statusFilter == status) {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            statusFilter = status
                        }
                    }
                }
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

    private var listContent: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(filteredGames) { game in
                    let isSelected = coordinator.selectedGameID == game.id
                    HStack(spacing: 11) {
                        CoverPosterView(title: game.title, urlString: game.coverURLString, width: 34, cornerRadius: 5)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(game.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text(game.platform.isEmpty ? game.status.displayName : "\(game.platform) · \(game.status.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(trailingLabel(for: game))
                            .font(.caption.weight(game.rating != nil ? .semibold : .regular))
                            .foregroundStyle(game.rating != nil ? Color.primary : Color.secondary)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 20)
                    .background(isSelected ? Color.gvSecondaryBackground : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        coordinator.selectedGameID = game.id
                    }
                    .contextMenu {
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

                    if game.id != filteredGames.last?.id {
                        Divider()
                            .padding(.leading, 65)
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var gridContent: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 112, maximum: 170), spacing: 14, alignment: .top)],
                spacing: 18
            ) {
                ForEach(filteredGames) { game in
                    let isSelected = coordinator.selectedGameID == game.id
                    Button {
                        coordinator.selectedGameID = game.id
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            CoverPosterView(title: game.title, urlString: game.coverURLString, cornerRadius: 7)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                                )
                            Text(game.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            HStack {
                                Text(game.status.displayName)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(trailingLabel(for: game))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .font(.caption2)
                        }
                    }
                    .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                }
            }
            .padding(20)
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
