import SwiftData
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct QueueView: View {
    enum QueueLayoutMode: String, CaseIterable {
        case grid
        case list
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedGameID: UUID?
    @State private var preferredLayoutMode: QueueLayoutMode? = nil
    @State private var dropTargetGameID: UUID? = nil
    @Namespace private var detailNamespace

    private var isExpandedCanvas: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var activeLayoutMode: QueueLayoutMode {
        preferredLayoutMode ?? (isExpandedCanvas ? .grid : .list)
    }

    private var queuedGames: [GameEntry] {
        allGames
            .filter { $0.status == .queued }
            .sorted { lhs, rhs in
                if lhs.queueOrder != rhs.queueOrder { return lhs.queueOrder < rhs.queueOrder }
                return lhs.addedAt < rhs.addedAt
            }
    }

    private var totalEstimatedSeconds: Int {
        queuedGames.compactMap { $0.isUnreleased ? nil : $0.effectiveTTBSeconds }.reduce(0, +)
    }

    private var queueRowSnapshots: [QueueRowSnapshot] {
        let showsReorder = queuedGames.count > 1
        return queuedGames.enumerated().map { index, game in
            QueueRowSnapshot(
                id: game.id,
                rank: index + 1,
                title: game.title,
                subtitle: rowSubtitle(for: game),
                rightLabel: rowRightLabel(for: game),
                coverURLString: game.coverURLString,
                isSelected: isInspected(game.id),
                showsReorderControl: showsReorder
            )
        }
    }

    var body: some View {
        AdaptiveCanvasBrowser(
            selectedGameID: $selectedGameID,
            allGames: allGames,
            zoomNamespace: detailNamespace,
            usesZoomTransition: activeLayoutMode == .grid
        ) {
            Group {
                if queuedGames.isEmpty {
                    ContentUnavailableView {
                        Label("Queue is Empty", systemImage: "list.bullet")
                    } description: {
                        Text("Add games you want to play next — including unreleased ones.")
                    } actions: {
                        Button("Add to Queue") {
                            coordinator.openAddGame(defaultStatus: .queued)
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.gvBackground)
                } else if activeLayoutMode == .grid {
                    queueGridContent
                        .background(Color.gvBackground)
                        .transition(.opacity)
                } else {
                    #if os(iOS)
                    QueueCollectionView(
                        rows: queueRowSnapshots,
                        summaryText: summaryText,
                        darkTheme: coordinator.darkTheme,
                        onSelect: selectGame,
                        onReorder: reorderGames(to:),
                        onStartPlaying: startPlaying(id:),
                        onMoveToTop: moveToTop(id:),
                        onDelete: deleteGame(id:)
                    )
                    .background(Color.gvBackground)
                    .transition(.opacity)
                    #else
                    List {
                        Section {
                            ForEach(queueRowSnapshots) { row in
                                QueueRowContent(row: row)
                                    .listRowBackground(
                                        row.isSelected
                                            ? Color.gvSecondaryBackground
                                            : Color.gvBackground
                                    )
                                    .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 16))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        selectGame(row.id)
                                    }
                                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                        Button {
                                            startPlaying(id: row.id)
                                        } label: {
                                            Label("Start", systemImage: "play.fill")
                                        }
                                        .tint(.accentColor)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            deleteGame(id: row.id)
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                    .contextMenu {
                                        Button("Start Playing", systemImage: "play.fill") {
                                            startPlaying(id: row.id)
                                        }
                                        if row.rank > 1 {
                                            Button("Move to Top", systemImage: "arrow.up.to.line") {
                                                moveToTop(id: row.id)
                                            }
                                        }
                                        Divider()
                                        Button("Delete", systemImage: "trash", role: .destructive) {
                                            deleteGame(id: row.id)
                                        }
                                    }
                            }
                            .onMove(perform: moveGames)
                        } header: {
                            summaryHeader
                                .textCase(nil)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(Color.gvBackground)
                    .transition(.opacity)
                    #endif
                }
            }
            .gvTabTitle("Queue")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    layoutToggleButton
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
                        coordinator.openAddGame(defaultStatus: .queued)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add to Queue")
                }
                #else
                ToolbarItemGroup(placement: .primaryAction) {
                    layoutToggleButton

                    DetailStyleMenuButton(onBeforeSwitch: {
                        withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
                            selectedGameID = nil
                        }
                    })

                    Button {
                        coordinator.openAddGame(defaultStatus: .queued)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add to Queue")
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

    private func isInspected(_ id: UUID) -> Bool {
        isExpandedCanvas
            && coordinator.detailPresentationStyle == .inspector
            && selectedGameID == id
    }

    private var layoutToggleButton: some View {
        Button {
            withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                preferredLayoutMode = activeLayoutMode == .grid ? .list : .grid
            }
        } label: {
            Image(systemName: activeLayoutMode == .grid ? "list.bullet" : "square.grid.2x2")
        }
        .accessibilityLabel(activeLayoutMode == .grid ? "Switch to List View" : "Switch to Poster Grid")
    }

    private var queueGridContent: some View {
        let minWidth: CGFloat = isExpandedCanvas ? 146 : 106
        let maxWidth: CGFloat = isExpandedCanvas ? 196 : 140
        let colSpacing: CGFloat = isExpandedCanvas ? 16 : 12
        let rowSpacing: CGFloat = isExpandedCanvas ? 22 : 16

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(summaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Spacer()
                    if queuedGames.count > 1 {
                        Text("Drag to reorder")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, isExpandedCanvas ? 20 : 16)
                .padding(.top, 8)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: minWidth, maximum: maxWidth), spacing: colSpacing, alignment: .top)],
                    spacing: rowSpacing
                ) {
                    ForEach(Array(queuedGames.enumerated()), id: \.element.id) { index, game in
                        queueGridCard(game: game, index: index, rank: index + 1)
                    }
                }
                .padding(.horizontal, isExpandedCanvas ? 20 : 16)
                .padding(.bottom, 24)
            }
        }
    }

    private func queueGridCard(game: GameEntry, index: Int, rank: Int) -> some View {
        let inspected = isInspected(game.id)
        let isTargeted = dropTargetGameID == game.id

        return Button {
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
                            .strokeBorder(
                                (isTargeted || inspected) ? Color.accentColor : Color.clear,
                                lineWidth: isTargeted ? 2.5 : 2
                            )
                            .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: inspected)
                    )
                    .gvMatchedTransitionSource(id: game.id, in: detailNamespace)

                Text(game.title)
                    .font((isExpandedCanvas ? Font.subheadline : Font.footnote).weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text("#\(rank) · \(rowRightLabel(for: game))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if queuedGames.count > 1 {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
        .draggable(game.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            dropTargetGameID = nil
            guard let raw = items.first,
                  let draggedID = UUID(uuidString: raw),
                  draggedID != game.id else {
                return false
            }
            var ids = queuedGames.map(\.id)
            guard let fromIndex = ids.firstIndex(of: draggedID),
                  let toIndex = ids.firstIndex(of: game.id) else {
                return false
            }
            let moved = ids.remove(at: fromIndex)
            ids.insert(moved, at: toIndex)
            reorderGames(to: ids)
            return true
        } isTargeted: { targeted in
            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                if targeted {
                    dropTargetGameID = game.id
                } else if dropTargetGameID == game.id {
                    dropTargetGameID = nil
                }
            }
        }
        .contextMenu {
            Button("Start Playing", systemImage: "play.fill") {
                startPlaying(game)
            }
            if index > 0 {
                Button("Move to Top", systemImage: "arrow.up.to.line") {
                    moveToTop(from: index)
                }
                Button("Move Up", systemImage: "arrow.up") {
                    moveGames(from: IndexSet(integer: index), to: index - 1)
                }
            }
            if index < queuedGames.count - 1 {
                Button("Move Down", systemImage: "arrow.down") {
                    moveGames(from: IndexSet(integer: index), to: index + 2)
                }
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                deleteGame(game)
            }
        }
    }

    #if os(macOS)
    private var summaryHeader: some View {
        HStack {
            Text(summaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer()
        }
        .padding(.bottom, 4)
    }
    #endif

    private var summaryText: String {
        let countLabel = queuedGames.count == 1 ? "1 game" : "\(queuedGames.count) games"
        if totalEstimatedSeconds > 0 {
            return "\(countLabel) · \(DurationFormatter.estimatedHours(seconds: totalEstimatedSeconds)) estimated"
        }
        return countLabel
    }

    private func rowSubtitle(for game: GameEntry) -> String {
        if game.isUnreleased {
            return game.platform.isEmpty ? "Unreleased" : "\(game.platform) · Unreleased"
        }
        if !game.platform.isEmpty && !game.genres.isEmpty {
            return "\(game.platform) · \(game.genres)"
        }
        return game.platform.isEmpty ? game.genres : game.platform
    }

    private func rowRightLabel(for game: GameEntry) -> String {
        if game.isUnreleased {
            return DurationFormatter.releaseMonthYear(from: game.releaseDate)
        }
        if let ttb = game.effectiveTTBSeconds {
            return DurationFormatter.estimatedHours(seconds: ttb)
        }
        return "—"
    }

    private func reorderGames(to orderedIDs: [UUID]) {
        let byID = Dictionary(uniqueKeysWithValues: queuedGames.map { ($0.id, $0) })
        var ordered: [GameEntry] = []
        var seen = Set<UUID>()
        for id in orderedIDs {
            if let game = byID[id], seen.insert(id).inserted {
                ordered.append(game)
            }
        }
        for game in queuedGames where seen.insert(game.id).inserted {
            ordered.append(game)
        }

        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            for (index, game) in ordered.enumerated() {
                game.queueOrder = index
                game.updatedAt = .now
            }
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func moveGames(from source: IndexSet, to destination: Int) {
        var reordered = queuedGames
        reordered.move(fromOffsets: source, toOffset: destination)
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            for (index, game) in reordered.enumerated() {
                game.queueOrder = index
                game.updatedAt = .now
            }
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func moveToTop(from index: Int) {
        moveGames(from: IndexSet(integer: index), to: 0)
    }

    private func moveToTop(id: UUID) {
        guard let index = queuedGames.firstIndex(where: { $0.id == id }), index > 0 else { return }
        moveToTop(from: index)
    }

    private func startPlaying(id: UUID) {
        guard let game = queuedGames.first(where: { $0.id == id }) else { return }
        startPlaying(game)
    }

    private func startPlaying(_ game: GameEntry) {
        withAnimation(Motion.resolve(Motion.heroPromote, reduceMotion: reduceMotion)) {
            game.transitionStatus(to: .playing, nextQueueOrder: 0)
            reindexQueue()
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func deleteGame(id: UUID) {
        guard let game = queuedGames.first(where: { $0.id == id }) else { return }
        deleteGame(game)
    }

    private func deleteGame(_ game: GameEntry) {
        if selectedGameID == game.id {
            selectedGameID = nil
        }
        if coordinator.selectedGameID == game.id {
            coordinator.selectedGameID = nil
        }
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            modelContext.delete(game)
            reindexQueue()
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func reindexQueue() {
        let remaining = allGames
            .filter { $0.status == .queued }
            .sorted { $0.queueOrder < $1.queueOrder }
        for (idx, item) in remaining.enumerated() {
            item.queueOrder = idx
        }
    }
}

private struct QueueRowSnapshot: Identifiable, Equatable {
    let id: UUID
    let rank: Int
    let title: String
    let subtitle: String
    let rightLabel: String
    let coverURLString: String?
    let isSelected: Bool
    let showsReorderControl: Bool

    func withRank(_ newRank: Int) -> QueueRowSnapshot {
        QueueRowSnapshot(
            id: id,
            rank: newRank,
            title: title,
            subtitle: subtitle,
            rightLabel: rightLabel,
            coverURLString: coverURLString,
            isSelected: isSelected,
            showsReorderControl: showsReorderControl
        )
    }
}

private struct QueueRowContent: View {
    let row: QueueRowSnapshot

    var body: some View {
        HStack(spacing: 12) {
            Text("\(row.rank)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 20, alignment: .center)

            CoverPosterView(title: row.title, urlString: row.coverURLString, width: 48, cornerRadius: 6)

            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(row.subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(row.rightLabel)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize()

            #if os(macOS)
            if row.showsReorderControl {
                Image(systemName: "line.3.horizontal")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 4)
            }
            #endif
        }
    }
}

#if os(iOS)
private struct QueueCollectionView: UIViewRepresentable {
    let rows: [QueueRowSnapshot]
    let summaryText: String
    let darkTheme: DarkTheme
    let onSelect: (UUID) -> Void
    let onReorder: ([UUID]) -> Void
    let onStartPlaying: (UUID) -> Void
    let onMoveToTop: (UUID) -> Void
    let onDelete: (UUID) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UICollectionView {
        let coordinator = context.coordinator
        coordinator.darkTheme = darkTheme
        coordinator.onSelect = onSelect
        coordinator.onReorder = onReorder
        coordinator.onStartPlaying = onStartPlaying
        coordinator.onMoveToTop = onMoveToTop
        coordinator.onDelete = onDelete
        let collectionView = coordinator.makeCollectionView()
        coordinator.apply(rows: rows, summaryText: summaryText)
        return collectionView
    }

    func updateUIView(_ uiView: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        let themeChanged = coordinator.darkTheme != darkTheme
        coordinator.darkTheme = darkTheme
        coordinator.onSelect = onSelect
        coordinator.onReorder = onReorder
        coordinator.onStartPlaying = onStartPlaying
        coordinator.onMoveToTop = onMoveToTop
        coordinator.onDelete = onDelete
        coordinator.apply(rows: rows, summaryText: summaryText)
        if themeChanged {
            for cell in uiView.visibleCells {
                cell.setNeedsUpdateConfiguration()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate {
        var darkTheme: DarkTheme = .charcoal
        var onSelect: ((UUID) -> Void)?
        var onReorder: (([UUID]) -> Void)?
        var onStartPlaying: ((UUID) -> Void)?
        var onMoveToTop: ((UUID) -> Void)?
        var onDelete: ((UUID) -> Void)?

        private var collectionView: UICollectionView!
        private var dataSource: UICollectionViewDiffableDataSource<Int, UUID>!

        private var orderedIDs: [UUID] = []
        private var rowsByID: [UUID: QueueRowSnapshot] = [:]
        private var summaryText: String = ""
        private var hasAppliedInitialSnapshot = false

        func makeCollectionView() -> UICollectionView {
            var listConfig = UICollectionLayoutListConfiguration(appearance: .plain)
            listConfig.backgroundColor = .clear
            listConfig.headerMode = .supplementary
            listConfig.headerTopPadding = 0
            listConfig.showsSeparators = true

            listConfig.itemSeparatorHandler = { [weak self] indexPath, sectionConfig in
                var config = sectionConfig
                config.topSeparatorVisibility = .hidden
                config.bottomSeparatorInsets = NSDirectionalEdgeInsets(top: 0, leading: 112, bottom: 0, trailing: 0)
                let count = self?.orderedIDs.count ?? 0
                config.bottomSeparatorVisibility = (indexPath.item == count - 1) ? .hidden : .visible
                return config
            }

            listConfig.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                guard let self, let id = self.dataSource.itemIdentifier(for: indexPath) else { return nil }
                let action = UIContextualAction(style: .normal, title: "Start") { [weak self] _, _, completion in
                    self?.onStartPlaying?(id)
                    completion(true)
                }
                action.image = UIImage(systemName: "play.fill")
                action.backgroundColor = .tintColor
                let config = UISwipeActionsConfiguration(actions: [action])
                config.performsFirstActionWithFullSwipe = true
                return config
            }

            listConfig.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                guard let self, let id = self.dataSource.itemIdentifier(for: indexPath) else { return nil }
                let action = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, completion in
                    self?.onDelete?(id)
                    completion(true)
                }
                action.image = UIImage(systemName: "trash")
                let config = UISwipeActionsConfiguration(actions: [action])
                config.performsFirstActionWithFullSwipe = false
                return config
            }

            let layout = UICollectionViewCompositionalLayout.list(using: listConfig)
            let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
            collectionView.backgroundColor = .clear
            collectionView.isOpaque = false
            collectionView.backgroundView = nil
            collectionView.contentInsetAdjustmentBehavior = .never
            collectionView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 24, right: 0)
            collectionView.delegate = self
            self.collectionView = collectionView

            let cellRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, UUID> { [weak self] cell, _, id in
                guard let self, let row = self.rowsByID[id] else { return }
                cell.backgroundColor = .clear
                cell.contentConfiguration = UIHostingConfiguration {
                    QueueRowContent(row: row)
                }
                .margins(.top, 10)
                .margins(.bottom, 10)
                .margins(.leading, 20)
                .margins(.trailing, 8)
                .background(.clear)

                cell.configurationUpdateHandler = { [weak self] cell, state in
                    guard let listCell = cell as? UICollectionViewListCell else { return }
                    var bg = UIBackgroundConfiguration.clear()
                    if state.cellDragState == .lifting || state.cellDragState == .dragging {
                        bg.backgroundColor = self?.darkTheme.secondaryUIColor ?? .secondarySystemBackground
                        bg.cornerRadius = 10
                    } else if state.isHighlighted || self?.rowsByID[id]?.isSelected == true {
                        bg.backgroundColor = self?.darkTheme.secondaryUIColor ?? .secondarySystemBackground
                    }
                    listCell.backgroundConfiguration = bg
                }
                cell.setNeedsUpdateConfiguration()

                if row.showsReorderControl {
                    cell.accessories = [
                        .reorder(
                            displayed: .always,
                            options: UICellAccessory.ReorderOptions(showsVerticalSeparator: false)
                        )
                    ]
                } else {
                    cell.accessories = []
                }
            }

            let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { [weak self] headerView, _, _ in
                guard let self else { return }
                self.configureHeader(headerView, text: self.summaryText)
            }

            dataSource = UICollectionViewDiffableDataSource<Int, UUID>(collectionView: collectionView) { collectionView, indexPath, id in
                collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: id)
            }

            dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
                guard kind == UICollectionView.elementKindSectionHeader else { return nil }
                return collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
            }

            dataSource.reorderingHandlers.canReorderItem = { [weak self] _ in
                (self?.orderedIDs.count ?? 0) > 1
            }

            dataSource.reorderingHandlers.didReorder = { [weak self] transaction in
                let newIDs = transaction.finalSnapshot.itemIdentifiers
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    var changedRankIDs: [UUID] = []
                    var updatedRows = self.rowsByID
                    for (index, id) in newIDs.enumerated() {
                        guard let existing = updatedRows[id] else { continue }
                        let newRank = index + 1
                        if existing.rank != newRank {
                            updatedRows[id] = existing.withRank(newRank)
                            changedRankIDs.append(id)
                        }
                    }
                    self.orderedIDs = newIDs
                    self.rowsByID = updatedRows
                    if !changedRankIDs.isEmpty {
                        var rankSnapshot = self.dataSource.snapshot()
                        let validChanged = changedRankIDs.filter { rankSnapshot.indexOfItem($0) != nil }
                        if !validChanged.isEmpty {
                            rankSnapshot.reconfigureItems(validChanged)
                            self.dataSource.apply(rankSnapshot, animatingDifferences: false)
                        }
                    }
                    self.onReorder?(newIDs)
                }
            }

            return collectionView
        }

        private func configureHeader(_ headerView: UICollectionViewListCell, text: String) {
            headerView.backgroundColor = .clear
            headerView.backgroundConfiguration = UIBackgroundConfiguration.clear()
            headerView.contentConfiguration = UIHostingConfiguration {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .margins(.top, 4)
            .margins(.bottom, 8)
            .margins(.leading, 20)
            .margins(.trailing, 20)
            .background(.clear)
        }

        func apply(rows: [QueueRowSnapshot], summaryText: String) {
            let newIDs = rows.map(\.id)
            let newRowsByID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
            let previousIDs = orderedIDs
            let previousRowsByID = rowsByID
            let previousSummaryText = self.summaryText

            let changedIDs = newIDs.filter { id in
                guard let old = previousRowsByID[id], let current = newRowsByID[id] else { return false }
                return old != current
            }

            orderedIDs = newIDs
            rowsByID = newRowsByID
            self.summaryText = summaryText

            let needsDataSourceApply = !hasAppliedInitialSnapshot || newIDs != previousIDs || !changedIDs.isEmpty
            let shouldAnimate = hasAppliedInitialSnapshot && (newIDs != previousIDs)
            hasAppliedInitialSnapshot = true

            if needsDataSourceApply {
                var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
                snapshot.appendSections([0])
                snapshot.appendItems(newIDs, toSection: 0)
                if !changedIDs.isEmpty {
                    snapshot.reconfigureItems(changedIDs)
                }
                dataSource.apply(snapshot, animatingDifferences: shouldAnimate)
            }

            if summaryText != previousSummaryText,
               let headerView = collectionView.supplementaryView(
                   forElementKind: UICollectionView.elementKindSectionHeader,
                   at: IndexPath(item: 0, section: 0)
               ) as? UICollectionViewListCell {
                configureHeader(headerView, text: summaryText)
            }
        }

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: true)
            guard let id = dataSource.itemIdentifier(for: indexPath) else { return }
            onSelect?(id)
        }

        func collectionView(
            _ collectionView: UICollectionView,
            contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
            point: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard let indexPath = indexPaths.first,
                  let id = dataSource.itemIdentifier(for: indexPath),
                  let row = rowsByID[id] else {
                return nil
            }

            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                var actions: [UIAction] = [
                    UIAction(title: "Start Playing", image: UIImage(systemName: "play.fill")) { [weak self] _ in
                        self?.onStartPlaying?(id)
                    }
                ]
                if row.rank > 1 {
                    actions.append(
                        UIAction(title: "Move to Top", image: UIImage(systemName: "arrow.up.to.line")) { [weak self] _ in
                            self?.onMoveToTop?(id)
                        }
                    )
                }
                let deleteAction = UIAction(
                    title: "Delete",
                    image: UIImage(systemName: "trash"),
                    attributes: .destructive
                ) { [weak self] _ in
                    self?.onDelete?(id)
                }
                let topMenu = UIMenu(options: .displayInline, children: actions)
                return UIMenu(children: [topMenu, deleteAction])
            }
        }
    }
}
#endif
