import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct QueueView: View {
    enum QueueLayoutMode: String, CaseIterable {
        case grid
        case list
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedGameID: UUID?
    /// Empty until the layout is switched by hand, then remembered.
    @AppStorage("queue.layout") private var preferredLayout = ""
    @State private var draggingGameID: UUID? = nil
    @State private var liveOrderedIDs: [UUID]? = nil
    @State private var lastDragSwapTime: Date = .distantPast
    @AppStorage("queue.readyCollapsed") private var isReadyCollapsed = false
    @AppStorage("queue.comingSoonCollapsed") private var isComingSoonCollapsed = false
    /// How many columns the list fits at its current width.
    @State private var columnCount = 1
    private let columnSpacing: CGFloat = 14
    #if os(iOS)
    /// Width of the whole tab, so opening the inspector doesn't swap one list for the other.
    @State private var canvasWidth: CGFloat = 0
    private let minColumnWidth: CGFloat = 380
    #else
    private let minColumnWidth: CGFloat = 400
    #endif

    private var isExpandedCanvas: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var activeLayoutMode: QueueLayoutMode {
        QueueLayoutMode(rawValue: preferredLayout) ?? (isExpandedCanvas ? .grid : .list)
    }

    /// Released games: the ranked, reorderable part of the queue.
    private var queuedGames: [GameEntry] { allGames.readyQueue() }

    /// Not out yet: listed by release date, never ranked.
    private var upcomingGames: [GameEntry] { allGames.comingSoonQueue() }

    /// Takes the sorted queue so a render sorts it once, not once per row.
    private func displayedOrder(of queuedGames: [GameEntry]) -> [GameEntry] {
        guard let liveIDs = liveOrderedIDs else { return queuedGames }
        let byID = Dictionary(uniqueKeysWithValues: queuedGames.map { ($0.id, $0) })
        var ordered: [GameEntry] = []
        var seen = Set<UUID>()
        for id in liveIDs {
            if let game = byID[id], seen.insert(id).inserted {
                ordered.append(game)
            }
        }
        for game in queuedGames where seen.insert(game.id).inserted {
            ordered.append(game)
        }
        return ordered
    }

    private func commitLiveReorder() {
        let finalIDs = liveOrderedIDs
        draggingGameID = nil
        liveOrderedIDs = nil
        if let finalIDs {
            reorderGames(to: finalIDs)
        }
    }

    private func cancelDragState() {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            draggingGameID = nil
            liveOrderedIDs = nil
        }
    }

    private var queueListSections: [QueueListSection] {
        let queuedGames = queuedGames
        let upcomingGames = upcomingGames
        let canReorder = queuedGames.count > 1
        let ready = queuedGames.enumerated().map { index, game in
            rowSnapshot(for: game, rank: index + 1, canReorder: canReorder)
        }
        let upcoming = upcomingGames.map { rowSnapshot(for: $0, rank: nil, canReorder: false) }
        return [
            QueueListSection(kind: .ready, detail: summaryText(for: queuedGames), isCollapsed: isReadyCollapsed, rows: ready),
            QueueListSection(kind: .comingSoon, detail: countText(upcomingGames.count), isCollapsed: isComingSoonCollapsed, rows: upcoming)
        ]
        .filter { !$0.rows.isEmpty }
        // A collapsed section keeps its header and drops its rows.
        .map { $0.isCollapsed ? $0.withoutRows() : $0 }
    }

    private func toggleSection(_ kind: QueueSectionKind) {
        withAnimation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion)) {
            switch kind {
            case .ready: isReadyCollapsed.toggle()
            case .comingSoon: isComingSoonCollapsed.toggle()
            }
        }
    }

    private func rowSnapshot(for game: GameEntry, rank: Int?, canReorder: Bool) -> QueueRowSnapshot {
        QueueRowSnapshot(
            id: game.id,
            rank: rank,
            releaseDate: rank == nil ? game.releaseDate : nil,
            title: game.title,
            subtitle: rowSubtitle(for: game),
            rightLabel: rowRightLabel(for: game),
            coverURLString: game.coverURLString,
            isSelected: isInspected(game.id),
            canReorder: canReorder
        )
    }

    var body: some View {
        canvas
        #if os(iOS)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { canvasWidth = $0 }
        #endif
    }

    private var canvas: some View {
        AdaptiveCanvasBrowser(
            selectedGameID: $selectedGameID,
            allGames: allGames
        ) {
            Group {
                if queuedGames.isEmpty && upcomingGames.isEmpty {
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
                    ScrollViewReader { proxy in
                        queueGridContent
                            .gvScrollsToLanding(proxy)
                    }
                        .gvToolbarFade()
                        .background { CanvasCoverWash(urlString: inspectedCoverURLString) }
                        .transition(.opacity)
                } else {
                    #if os(iOS)
                    if isExpandedCanvas && canvasWidth >= 800 {
                        queueColumnsList
                    } else {
                    QueueCollectionView(
                        sections: queueListSections,
                        darkTheme: coordinator.darkTheme,
                        onSelect: selectGame,
                        onReorder: reorderGames(to:),
                        onStartPlaying: startPlaying(id:),
                        onMoveToTop: moveToTop(id:),
                        onDelete: deleteGame(id:),
                        onToggleSection: toggleSection,
                        landingGameID: coordinator.landingGameID
                    )
                    // Rows scroll to the bottom of the screen; the collection view insets its content to compensate.
                    .ignoresSafeArea(.container, edges: .bottom)
                    .frame(maxWidth: isExpandedCanvas ? 860 : .infinity)
                    .frame(maxWidth: .infinity)
                    .background { CanvasCoverWash(urlString: inspectedCoverURLString) }
                    .transition(.opacity)
                    }
                    #else
                    queueColumnsList
                    #endif
                }
            }
            .onChange(of: coordinator.landingGameID, initial: true) { _, id in
                if queuedGames.contains(where: { $0.id == id }) { isReadyCollapsed = false }
                if upcomingGames.contains(where: { $0.id == id }) { isComingSoonCollapsed = false }
            }
            .gvTabTitle("Queue")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    layoutToggleButton
                }
                ToolbarItemGroup(placement: .primaryAction) {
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

    private var queueColumnsList: some View {
        ScrollViewReader { proxy in
            queueColumnsContent
                .gvScrollsToLanding(proxy)
        }
        .gvToolbarFade()
        .background { CanvasCoverWash(urlString: inspectedCoverURLString) }
        .transition(.opacity)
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

    /// Tints the canvas only while a game is open beside the list; an unselected list stays neutral.
    private var inspectedCoverURLString: String? {
        allGames.first { isInspected($0.id) }?.coverURLString
    }

    private func isInspected(_ id: UUID) -> Bool {
        false
    }

    private var layoutToggleButton: some View {
        Button {
            withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                preferredLayout = (activeLayoutMode == .grid ? QueueLayoutMode.list : .grid).rawValue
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
        let queuedGames = queuedGames
        let upcomingGames = upcomingGames
        let displayedGames = displayedOrder(of: queuedGames)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !queuedGames.isEmpty {
                    QueueSectionHeader(
                        kind: .ready,
                        detail: summaryText(for: queuedGames),
                        hint: isExpandedCanvas && queuedGames.count > 1 ? "Drag to prioritize" : nil,
                        isCollapsed: isReadyCollapsed,
                        onToggle: { toggleSection(.ready) }
                    )
                    .gvHeaderRow()
                    .padding(.horizontal, isExpandedCanvas ? 20 : 16)
                    .padding(.top, GVHeaderRow.topInset)
                }

                if !queuedGames.isEmpty && !isReadyCollapsed {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: minWidth, maximum: maxWidth), spacing: colSpacing, alignment: .top)],
                        spacing: rowSpacing
                    ) {
                        ForEach(Array(displayedGames.enumerated()), id: \.element.id) { index, game in
                            queueGridCard(game: game, index: index, readyCount: queuedGames.count)
                        }
                    }
                    .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: displayedGames.map(\.id))
                    .padding(.horizontal, isExpandedCanvas ? 20 : 16)
                    .padding(.bottom, 14)
                    .transition(.opacity)
                }

                if !upcomingGames.isEmpty {
                    QueueSectionHeader(
                        kind: .comingSoon,
                        detail: countText(upcomingGames.count),
                        isCollapsed: isComingSoonCollapsed,
                        onToggle: { toggleSection(.comingSoon) }
                    )
                        .gvHeaderRow()
                        .padding(.horizontal, isExpandedCanvas ? 20 : 16)
                        .padding(.top, queuedGames.isEmpty ? GVHeaderRow.topInset : 10)

                    if !isComingSoonCollapsed {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: minWidth, maximum: maxWidth), spacing: colSpacing, alignment: .top)],
                            spacing: rowSpacing
                        ) {
                            ForEach(upcomingGames) { game in
                                upcomingGridCard(game: game)
                            }
                        }
                        .padding(.horizontal, isExpandedCanvas ? 20 : 16)
                        .padding(.bottom, 24)
                        .transition(.opacity)
                    }
                }
            }
        }
        .onDrop(
            of: [.text],
            delegate: QueueGridContainerDropDelegate(
                draggingGameID: $draggingGameID,
                onCommit: commitLiveReorder
            )
        )
        #if os(macOS)
        .onHover { hovering in
            if hovering && NSEvent.pressedMouseButtons == 0 && draggingGameID != nil {
                cancelDragState()
            }
        }
        #endif
        .onDisappear {
            cancelDragState()
        }
        .onChange(of: activeLayoutMode) { _, _ in
            cancelDragState()
        }
    }

    private func queueGridCard(game: GameEntry, index: Int, readyCount: Int) -> some View {
        GVHoverReader { isPointerOver in
            queueGridCardContent(game: game, index: index, readyCount: readyCount, isPointerOver: isPointerOver)
        }
    }

    private func queueGridCardContent(game: GameEntry, index: Int, readyCount: Int, isPointerOver: Bool) -> some View {
        let rank = index + 1
        let inspected = isInspected(game.id)
        let isDragging = draggingGameID == game.id
        let isHovered = isPointerOver && draggingGameID == nil
        let isUpNext = rank == 1

        return VStack(alignment: .leading, spacing: isExpandedCanvas ? 7 : 6) {
            HStack(alignment: .center, spacing: 6) {
                Text("\(rank)")
                    .font((isExpandedCanvas ? Font.caption : Font.caption2).weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(isUpNext ? Color.white : Color.primary.opacity(0.74))
                    .frame(minWidth: isExpandedCanvas ? 22 : 19, minHeight: isExpandedCanvas ? 20 : 18)
                    .padding(.horizontal, rank >= 10 ? 5 : 2)
                    .background(
                        Capsule()
                            .fill(isUpNext ? GameStatus.queued.solidFillColor : Color.gvSecondaryBackground)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isUpNext ? GameStatus.queued.solidFillColor : Color.gvBorder,
                                lineWidth: 0.5
                            )
                    )

                if isUpNext {
                    Text("UP NEXT")
                        .font(.system(size: isExpandedCanvas ? 10 : 9, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(GameStatus.queued.tintColor)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                } else {
                    Rectangle()
                        .fill(Color.gvSeparator.opacity(0.65))
                        .frame(height: 0.5)
                }
            }

            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                cornerRadius: 10,
                badgeText: game.releaseCountdownLabel,
                elevation: .subtle
            )
            .overlay {
                if isDragging {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            Color.accentColor.opacity(0.65),
                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                        )
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(inspected ? Color.accentColor : Color.clear, lineWidth: 2)
                        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: inspected)
                }
            }
            .gvGrowSource(game.id, .cover)
            .gvLanding(game.id)

            Text(game.title)
                .font((isExpandedCanvas ? Font.subheadline : Font.footnote).weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(isExpandedCanvas ? 2 : 1)
                .multilineTextAlignment(.leading)

            Text(gridSubtitle(for: game))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .opacity(isDragging ? 0.28 : 1.0)
        .scaleEffect(isDragging ? 0.96 : (isHovered ? 1.015 : 1.0))
        .animation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion), value: isHovered)
        .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: isDragging)
        .contentShape(Rectangle())
        .onTapGesture {
            if draggingGameID != nil {
                cancelDragState()
            } else {
                selectGame(game.id)
            }
        }
        .onDrag {
            draggingGameID = game.id
            if liveOrderedIDs == nil {
                liveOrderedIDs = queuedGames.map(\.id)
            }
            lastDragSwapTime = .distantPast
            return NSItemProvider(object: game.id.uuidString as NSString)
        } preview: {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: isExpandedCanvas ? 136 : 100,
                cornerRadius: 10,
                badgeText: game.releaseCountdownLabel,
                elevation: .hero
            )
            .environment(\.gvDarkTheme, coordinator.darkTheme)
        }
        .onDrop(
            of: [.text],
            delegate: QueueGridItemDropDelegate(
                targetID: game.id,
                draggingGameID: $draggingGameID,
                liveOrderedIDs: $liveOrderedIDs,
                lastSwapTime: $lastDragSwapTime,
                reduceMotion: reduceMotion,
                fallbackIDs: { queuedGames.map(\.id) },
                onCommit: commitLiveReorder
            )
        )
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
            if index < readyCount - 1 {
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

    private func upcomingGridCard(game: GameEntry) -> some View {
        let inspected = isInspected(game.id)

        return Button {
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
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(inspected ? Color.accentColor : Color.clear, lineWidth: 2)
                        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: inspected)
                }
                .gvGrowSource(game.id, .cover)
                .gvLanding(game.id)

                Text(game.title)
                    .font((isExpandedCanvas ? Font.subheadline : Font.footnote).weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(isExpandedCanvas ? 2 : 1)
                    .multilineTextAlignment(.leading)

                Text(gridSubtitle(for: game))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
        .contextMenu { upcomingContextMenu(for: game) }
    }

    @ViewBuilder
    private func upcomingContextMenu(for game: GameEntry) -> some View {
        Button("Edit Details", systemImage: "pencil") {
            coordinator.editingGameID = game.id
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            deleteGame(game)
        }
    }

    private var queueColumnsContent: some View {
        let queuedGames = queuedGames
        let upcomingGames = upcomingGames
        let displayedGames = displayedOrder(of: queuedGames)
        let columns = columnCount

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !queuedGames.isEmpty {
                    QueueSectionHeader(
                        kind: .ready,
                        detail: summaryText(for: queuedGames),
                        isCollapsed: isReadyCollapsed,
                        onToggle: { toggleSection(.ready) }
                    )
                    .gvHeaderRow()

                    if !isReadyCollapsed {
                        let slots = QueueColumnSlots(count: displayedGames.count, columns: columns)
                        QueueColumnsLayout(columns: columns, spacing: columnSpacing) {
                            ForEach(Array(displayedGames.enumerated()), id: \.element.id) { index, game in
                                queueColumnRow(game: game, index: index, readyCount: queuedGames.count, slot: slots.slot(at: index))
                            }
                        }
                        .background(alignment: .top) { QueueColumnPlates(slots: slots, spacing: columnSpacing) }
                        .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: displayedGames.map(\.id))
                        .transition(.opacity)
                    }
                }

                if !upcomingGames.isEmpty {
                    QueueSectionHeader(
                        kind: .comingSoon,
                        detail: countText(upcomingGames.count),
                        isCollapsed: isComingSoonCollapsed,
                        onToggle: { toggleSection(.comingSoon) }
                    )
                        .gvHeaderRow()
                        .padding(.top, queuedGames.isEmpty ? 0 : 10)

                    if !isComingSoonCollapsed {
                        let slots = QueueColumnSlots(count: upcomingGames.count, columns: columns)
                        QueueColumnsLayout(columns: columns, spacing: columnSpacing) {
                            ForEach(Array(upcomingGames.enumerated()), id: \.element.id) { index, game in
                                upcomingColumnRow(game: game, slot: slots.slot(at: index))
                            }
                        }
                        .background(alignment: .top) { QueueColumnPlates(slots: slots, spacing: columnSpacing) }
                        .transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, GVHeaderRow.topInset)
            .padding(.bottom, 32)
        }
        .onGeometryChange(for: Int.self) { proxy in
            min(4, max(1, Int((proxy.size.width - 40) / minColumnWidth)))
        } action: { count in
            columnCount = count
        }
        .onDrop(
            of: [.text],
            delegate: QueueGridContainerDropDelegate(
                draggingGameID: $draggingGameID,
                onCommit: commitLiveReorder
            )
        )
        #if os(macOS)
        .onHover { hovering in
            if hovering && NSEvent.pressedMouseButtons == 0 && draggingGameID != nil {
                cancelDragState()
            }
        }
        #endif
        .onDisappear {
            cancelDragState()
        }
        .onChange(of: activeLayoutMode) { _, _ in
            cancelDragState()
        }
    }

    private func upcomingColumnRow(game: GameEntry, slot: QueueColumnSlots.Slot) -> some View {
        GVHoverReader { isPointerOver in
            upcomingColumnRowContent(game: game, slot: slot, isHovered: isPointerOver && draggingGameID == nil)
        }
    }

    private func upcomingColumnRowContent(game: GameEntry, slot: QueueColumnSlots.Slot, isHovered: Bool) -> some View {
        HStack(spacing: 10) {
            QueueReleaseDayLabel(date: game.releaseDate)

            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: QueueColumnSlots.coverWidth,
                cornerRadius: 6,
                elevation: .subtle
            )
            .gvLanding(game.id)
            .gvGrowSource(game.id, .cover)

            rowText(title: game.title, details: [rowRightLabel(for: game)])
        }
        .modifier(QueueColumnRow(slot: slot, fill: rowFill(isSelected: isInspected(game.id), isHovered: isHovered)))
        .animation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion), value: isHovered)
        .contentShape(Rectangle())
        .onTapGesture { selectGame(game.id) }
        .accessibilityAddTraits(.isButton)
        .contextMenu { upcomingContextMenu(for: game) }
    }

    private func queueColumnRow(game: GameEntry, index: Int, readyCount: Int, slot: QueueColumnSlots.Slot) -> some View {
        GVHoverReader { isPointerOver in
            queueColumnRowContent(game: game, index: index, readyCount: readyCount, slot: slot, isPointerOver: isPointerOver)
        }
    }

    private func queueColumnRowContent(game: GameEntry, index: Int, readyCount: Int, slot: QueueColumnSlots.Slot, isPointerOver: Bool) -> some View {
        let rank = index + 1
        #if os(iOS)
        // A long press for the menu also starts a drag that may never report its end.
        let isDragging = draggingGameID == game.id && lastDragSwapTime != .distantPast
        #else
        let isDragging = draggingGameID == game.id
        #endif
        let isHovered = isPointerOver && draggingGameID == nil

        return HStack(spacing: 10) {
            QueueRankLabel(rank: rank)

            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: QueueColumnSlots.coverWidth,
                cornerRadius: 6,
                elevation: .subtle
            )
            .gvLanding(game.id)
            .gvGrowSource(game.id, .cover)

            rowText(title: game.title, details: [rowRightLabel(for: game)])
        }
        .modifier(QueueColumnRow(slot: slot, fill: rowFill(isSelected: isInspected(game.id), isHovered: isHovered)))
        .overlay(alignment: .trailing) {
            // Lives in the trailing padding so it can appear on hover without moving the text.
            if readyCount > 1 {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .opacity(isHovered ? 1 : 0)
                    .padding(.trailing, 9)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            if isDragging {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        Color.accentColor.opacity(0.65),
                        style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                    )
                    .padding(4)
            }
        }
        .opacity(isDragging ? 0.28 : 1.0)
        .animation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion), value: isHovered)
        .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: isDragging)
        .contentShape(Rectangle())
        .onTapGesture {
            #if os(iOS)
            cancelDragState()
            selectGame(game.id)
            #else
            if draggingGameID != nil {
                cancelDragState()
            } else {
                selectGame(game.id)
            }
            #endif
        }
        .onDrag {
            draggingGameID = game.id
            if liveOrderedIDs == nil {
                liveOrderedIDs = queuedGames.map(\.id)
            }
            lastDragSwapTime = .distantPast
            return NSItemProvider(object: game.id.uuidString as NSString)
        } preview: {
            CoverPosterView(
                title: game.title,
                urlString: game.coverURLString,
                width: 84,
                cornerRadius: 9,
                badgeText: game.releaseCountdownLabel,
                elevation: .hero
            )
            .environment(\.gvDarkTheme, coordinator.darkTheme)
        }
        .onDrop(
            of: [.text],
            delegate: QueueGridItemDropDelegate(
                targetID: game.id,
                draggingGameID: $draggingGameID,
                liveOrderedIDs: $liveOrderedIDs,
                lastSwapTime: $lastDragSwapTime,
                reduceMotion: reduceMotion,
                fallbackIDs: { queuedGames.map(\.id) },
                onCommit: commitLiveReorder
            )
        )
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
            if index < readyCount - 1 {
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

    private func rowText(title: String, details: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(QueueColumnSlots.titleLines)
                .help(title)
            Text(details.filter { !$0.isEmpty && $0 != "—" }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rowFill(isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected { return .gvSecondaryBackground }
        return isHovered ? Color.gvSecondaryBackground.opacity(0.55) : .clear
    }

    private func gridSubtitle(for game: GameEntry) -> String {
        rowRightLabel(for: game)
    }

    private func summaryText(for readyGames: [GameEntry]) -> String {
        let countLabel = countText(readyGames.count)
        let totalSeconds = readyGames.compactMap(\.effectiveTTBSeconds).reduce(0, +)
        if totalSeconds > 0 {
            return "\(countLabel) · \(DurationFormatter.estimatedHours(seconds: totalSeconds))"
        }
        return countLabel
    }

    private func countText(_ count: Int) -> String {
        count == 1 ? "1 game" : "\(count) games"
    }

    private func rowSubtitle(for game: GameEntry) -> String {
        game.genres
    }

    private func rowRightLabel(for game: GameEntry) -> String {
        if game.isUnreleased {
            return game.releaseCountdownLabel ?? "Soon"
        }
        if let ttb = game.effectiveTTBSeconds {
            return DurationFormatter.estimatedHours(seconds: ttb)
        }
        return "—"
    }

    private func reorderGames(to orderedIDs: [UUID]) {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            draggingGameID = nil
            liveOrderedIDs = nil
            allGames.applyReadyQueueOrder(orderedIDs)
            try? modelContext.save()
        }
        SharedModelContainer.reloadWidgets()
    }

    private func moveGames(from source: IndexSet, to destination: Int) {
        var reordered = queuedGames.map(\.id)
        reordered.move(fromOffsets: source, toOffset: destination)
        reorderGames(to: reordered)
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
        guard let game = allGames.first(where: { $0.id == id }) else { return }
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
        for (index, item) in allGames.queuedByPriority().enumerated() {
            item.queueOrder = index
        }
    }
}

private enum QueueSectionKind: Int {
    case ready
    case comingSoon

    var title: String {
        switch self {
        case .ready: "Ready to Play"
        case .comingSoon: "Coming Soon"
        }
    }
}

private struct QueueListSection {
    let kind: QueueSectionKind
    let detail: String
    let isCollapsed: Bool
    let rows: [QueueRowSnapshot]

    func withoutRows() -> QueueListSection {
        QueueListSection(kind: kind, detail: detail, isCollapsed: isCollapsed, rows: [])
    }
}

private struct QueueSectionHeader: View {
    let kind: QueueSectionKind
    let detail: String
    var hint: String? = nil
    let isCollapsed: Bool
    let onToggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(kind.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.primary)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                    .animation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion), value: isCollapsed)
                    .accessibilityHidden(true)
                Text(detail)
                    #if os(iOS)
                    .font(.subheadline)
                    #else
                    .font(.caption)
                    #endif
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let hint, !isCollapsed {
                    Label(hint, systemImage: "arrow.up.arrow.down")
                        .labelIconToTitleSpacing(4)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        .accessibilityHint(isCollapsed ? "Shows the games in this section" : "Hides the games in this section")
    }
}

/// Release day in the rank column, matching the Timeline's date gutter.
private struct QueueReleaseDayLabel: View {
    let date: Date?

    var body: some View {
        VStack(spacing: 0) {
            if let date {
                Text(date, format: .dateTime.day())
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .frame(width: 30)
    }
}

/// Where each game sits when a list is split into columns filled top to bottom.
private struct QueueColumnSlots {
    struct Slot {
        let isTop: Bool
        let isBottom: Bool
    }

    // Touch screens get bigger rows, so a long title wraps instead of being cut off.
    #if os(iOS)
    static let rowHeight: CGFloat = 92
    static let coverWidth: CGFloat = 52
    static let titleLines = 2
    static let trailingPadding: CGFloat = 12
    #else
    static let rowHeight: CGFloat = 68
    static let coverWidth: CGFloat = 40
    static let titleLines = 1
    /// Room for the drag handle that appears on hover.
    static let trailingPadding: CGFloat = 28
    #endif

    let count: Int
    let columns: Int

    var rowsPerColumn: Int { max(1, (count + columns - 1) / columns) }

    func rows(inColumn column: Int) -> Int {
        min(rowsPerColumn, max(0, count - column * rowsPerColumn))
    }

    func slot(at index: Int) -> Slot {
        let row = index % rowsPerColumn
        return Slot(isTop: row == 0, isBottom: row == rowsPerColumn - 1 || index == count - 1)
    }
}

/// One flat set of rows placed in columns, so a row dragged across columns keeps its identity and slides.
private struct QueueColumnsLayout: Layout {
    let columns: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let slots = QueueColumnSlots(count: subviews.count, columns: columns)
        return CGSize(width: proposal.width ?? 400, height: CGFloat(slots.rows(inColumn: 0)) * QueueColumnSlots.rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let slots = QueueColumnSlots(count: subviews.count, columns: columns)
        let width = (bounds.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        for (index, subview) in subviews.enumerated() {
            let column = index / slots.rowsPerColumn
            let row = index % slots.rowsPerColumn
            subview.place(
                at: CGPoint(
                    x: bounds.minX + CGFloat(column) * (width + spacing),
                    y: bounds.minY + CGFloat(row) * QueueColumnSlots.rowHeight
                ),
                proposal: ProposedViewSize(width: width, height: QueueColumnSlots.rowHeight)
            )
        }
    }
}

/// The card behind each column, only as tall as its rows.
private struct QueueColumnPlates: View {
    let slots: QueueColumnSlots
    let spacing: CGFloat

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(0..<slots.columns, id: \.self) { column in
                Color.clear
                    .frame(height: CGFloat(slots.rows(inColumn: column)) * QueueColumnSlots.rowHeight)
                    .modifier(QueueListCard())
                    .opacity(slots.rows(inColumn: column) > 0 ? 1 : 0)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Padding, highlight and separator for one row inside a column card.
private struct QueueColumnRow: ViewModifier {
    let slot: QueueColumnSlots.Slot
    let fill: Color

    func body(content: Content) -> some View {
        content
            .padding(.leading, 10)
            .padding(.trailing, QueueColumnSlots.trailingPadding)
            .frame(height: QueueColumnSlots.rowHeight)
            .background(
                fill,
                in: UnevenRoundedRectangle(
                    topLeadingRadius: slot.isTop ? 14 : 0,
                    bottomLeadingRadius: slot.isBottom ? 14 : 0,
                    bottomTrailingRadius: slot.isBottom ? 14 : 0,
                    topTrailingRadius: slot.isTop ? 14 : 0,
                    style: .continuous
                )
            )
            .overlay(alignment: .bottom) {
                if !slot.isBottom {
                    GVHairline().padding(.leading, 60 + QueueColumnSlots.coverWidth)
                }
            }
    }
}

private struct QueueListCard: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .background(Color.gvCardBackground, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.gvBorder, lineWidth: 0.5))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.055), radius: 8, x: 0, y: 2)
    }
}

private struct QueueRowSnapshot: Identifiable, Equatable {
    let id: UUID
    let rank: Int?
    /// Set only for unreleased games, which show a date where ranked games show a number.
    let releaseDate: Date?
    let title: String
    let subtitle: String
    let rightLabel: String
    let coverURLString: String?
    let isSelected: Bool
    let canReorder: Bool

    func withRank(_ newRank: Int) -> QueueRowSnapshot {
        QueueRowSnapshot(
            id: id,
            rank: newRank,
            releaseDate: releaseDate,
            title: title,
            subtitle: subtitle,
            rightLabel: rightLabel,
            coverURLString: coverURLString,
            isSelected: isSelected,
            canReorder: canReorder
        )
    }
}

/// Quiet rank numeral for list rows; only the next game up gets a filled pill.
private struct QueueRankLabel: View {
    let rank: Int

    var body: some View {
        let isUpNext = rank == 1

        Text("\(rank)")
            .font(isUpNext ? .footnote.weight(.bold) : .callout.weight(.medium))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(isUpNext ? Color.white : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: 30, height: 24)
            .background(isUpNext ? GameStatus.queued.solidFillColor : Color.clear, in: Capsule())
    }
}

private struct QueueRowContent: View {
    static let coverWidth: CGFloat = 56
    static let liftInset: CGFloat = 8
    static let liftCornerRadius: CGFloat = 12

    let row: QueueRowSnapshot

    var body: some View {
        HStack(spacing: 12) {
            if let rank = row.rank {
                QueueRankLabel(rank: rank)
            } else {
                QueueReleaseDayLabel(date: row.releaseDate)
            }

            CoverPosterView(title: row.title, urlString: row.coverURLString, width: Self.coverWidth, cornerRadius: 7)

            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Text(details)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var details: String {
        [row.rightLabel, row.subtitle]
            .filter { !$0.isEmpty && $0 != "—" }
            .joined(separator: " · ")
    }
}

#if os(iOS)
private struct QueueCollectionView: UIViewRepresentable {
    let sections: [QueueListSection]
    let darkTheme: DarkTheme
    let onSelect: (UUID) -> Void
    let onReorder: ([UUID]) -> Void
    let onStartPlaying: (UUID) -> Void
    let onMoveToTop: (UUID) -> Void
    let onDelete: (UUID) -> Void
    let onToggleSection: (QueueSectionKind) -> Void
    let landingGameID: UUID?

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
        coordinator.onToggleSection = onToggleSection
        let collectionView = coordinator.makeCollectionView()
        coordinator.apply(sections: sections)
        coordinator.land(on: landingGameID)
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
        coordinator.onToggleSection = onToggleSection
        coordinator.apply(sections: sections)
        coordinator.land(on: landingGameID)
        if themeChanged {
            for cell in uiView.visibleCells {
                cell.setNeedsUpdateConfiguration()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate, UICollectionViewDragDelegate, UICollectionViewDropDelegate {
        var darkTheme: DarkTheme = .charcoal
        var onSelect: ((UUID) -> Void)?
        var onReorder: (([UUID]) -> Void)?
        var onStartPlaying: ((UUID) -> Void)?
        var onMoveToTop: ((UUID) -> Void)?
        var onDelete: ((UUID) -> Void)?
        var onToggleSection: ((QueueSectionKind) -> Void)?

        private var collectionView: UICollectionView!
        private var dataSource: UICollectionViewDiffableDataSource<Int, UUID>!

        private var orderedIDs: [UUID] = []
        private var rowsByID: [UUID: QueueRowSnapshot] = [:]
        private var sections: [QueueListSection] = []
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
                config.bottomSeparatorInsets = NSDirectionalEdgeInsets(top: 0, leading: 74 + QueueRowContent.coverWidth, bottom: 0, trailing: 0)
                let sections = self?.sections ?? []
                let count = sections.indices.contains(indexPath.section) ? sections[indexPath.section].rows.count : 0
                config.bottomSeparatorVisibility = (indexPath.item == count - 1) ? .hidden : .visible
                return config
            }

            listConfig.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                guard let self,
                      let id = self.dataSource.itemIdentifier(for: indexPath),
                      self.rowsByID[id]?.rank != nil else { return nil }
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

            let layout = UICollectionViewCompositionalLayout { _, environment in
                let section = NSCollectionLayoutSection.list(using: listConfig, layoutEnvironment: environment)
                // Headers are transparent, so a pinned one would sit on top of scrolling rows.
                section.boundarySupplementaryItems.forEach { $0.pinToVisibleBounds = false }
                return section
            }
            let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
            collectionView.backgroundColor = .clear
            collectionView.isOpaque = false
            collectionView.backgroundView = nil
            collectionView.contentInsetAdjustmentBehavior = .always
            collectionView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 24, right: 0)
            collectionView.delegate = self
            // Hold a row and drag it to reorder; holding still opens its menu.
            collectionView.dragInteractionEnabled = true
            collectionView.dragDelegate = self
            collectionView.dropDelegate = self
            self.collectionView = collectionView

            let cellRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, UUID> { [weak self] cell, _, id in
                guard let self, let row = self.rowsByID[id] else { return }
                cell.backgroundColor = .clear
                cell.contentConfiguration = UIHostingConfiguration {
                    QueueRowContent(row: row)
                }
                .margins(.vertical, 4)
                .margins(.leading, 20)
                .margins(.trailing, 12)
                .background(.clear)

                cell.configurationUpdateHandler = { [weak self] cell, state in
                    guard let listCell = cell as? UICollectionViewListCell else { return }
                    var bg = UIBackgroundConfiguration.clear()
                    if state.isHighlighted || self?.rowsByID[id]?.isSelected == true {
                        bg.backgroundColor = self?.darkTheme.secondaryUIColor ?? .secondarySystemBackground
                        // The drag preview brings its own background. Same shape here, so a row doesn't change outline when it lifts.
                        bg.cornerRadius = QueueRowContent.liftCornerRadius
                        bg.backgroundInsets = NSDirectionalEdgeInsets(
                            top: 0, leading: QueueRowContent.liftInset, bottom: 0, trailing: QueueRowContent.liftInset
                        )
                    }
                    listCell.backgroundConfiguration = bg
                }
                cell.setNeedsUpdateConfiguration()
            }

            let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { [weak self] headerView, _, indexPath in
                guard let self, self.sections.indices.contains(indexPath.section) else { return }
                self.configureHeader(headerView, section: self.sections[indexPath.section])
            }

            dataSource = UICollectionViewDiffableDataSource<Int, UUID>(collectionView: collectionView) { collectionView, indexPath, id in
                collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: id)
            }

            dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
                guard kind == UICollectionView.elementKindSectionHeader else { return nil }
                return collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
            }

            return collectionView
        }

        private func configureHeader(_ headerView: UICollectionViewListCell, section: QueueListSection) {
            headerView.backgroundColor = .clear
            headerView.backgroundConfiguration = UIBackgroundConfiguration.clear()
            let isFirst = section.kind == sections.first?.kind
            headerView.contentConfiguration = UIHostingConfiguration {
                QueueSectionHeader(
                    kind: section.kind,
                    detail: section.detail,
                    isCollapsed: section.isCollapsed,
                    onToggle: { [weak self] in self?.onToggleSection?(section.kind) }
                )
                .gvHeaderRow()
            }
            .minSize(height: 0)
            .margins(.top, isFirst ? GVHeaderRow.topInset : 22)
            .margins(.bottom, 8)
            .margins(.leading, 20)
            .margins(.trailing, 20)
            .background(.clear)
        }

        func apply(sections newSections: [QueueListSection]) {
            let rows = newSections.flatMap(\.rows)
            let newIDs = rows.map(\.id)
            let newRowsByID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
            let previousSections = sections
            let layoutChanged = newIDs != orderedIDs
                || newSections.map(\.kind) != previousSections.map(\.kind)
                || newSections.map(\.rows.count) != previousSections.map(\.rows.count)
            let changedIDs = newIDs.filter { id in
                guard let old = rowsByID[id], let current = newRowsByID[id] else { return false }
                return old != current
            }

            sections = newSections
            orderedIDs = newIDs
            rowsByID = newRowsByID

            let isInitial = !hasAppliedInitialSnapshot
            hasAppliedInitialSnapshot = true

            if isInitial || layoutChanged || !changedIDs.isEmpty {
                var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
                for section in newSections {
                    snapshot.appendSections([section.kind.rawValue])
                    snapshot.appendItems(section.rows.map(\.id), toSection: section.kind.rawValue)
                }
                if !changedIDs.isEmpty {
                    snapshot.reconfigureItems(changedIDs)
                }
                dataSource.apply(snapshot, animatingDifferences: !isInitial && layoutChanged && !UIAccessibility.isReduceMotionEnabled)
            }

            for (index, section) in newSections.enumerated() {
                let previous = previousSections.indices.contains(index) ? previousSections[index] : nil
                guard previous?.kind != section.kind || previous?.detail != section.detail || previous?.isCollapsed != section.isCollapsed,
                      let headerView = collectionView.supplementaryView(
                          forElementKind: UICollectionView.elementKindSectionHeader,
                          at: IndexPath(item: 0, section: index)
                      ) as? UICollectionViewListCell else { continue }
                configureHeader(headerView, section: section)
            }
        }

        private var landedID: UUID?

        /// Scrolls to a just-added game and settles its row into place.
        func land(on id: UUID?) {
            guard let id else {
                landedID = nil
                return
            }
            guard id != landedID, rowsByID[id] != nil else { return }
            landedID = id
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, let indexPath = self.dataSource.indexPath(for: id) else { return }
                self.collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
                self.collectionView.layoutIfNeeded()
                guard !UIAccessibility.isReduceMotionEnabled,
                      let cell = self.collectionView.cellForItem(at: indexPath) else { return }
                cell.transform = CGAffineTransform(scaleX: 1.06, y: 1.06)
                UIView.animate(springDuration: 0.5, bounce: 0.2, delay: 0.1) {
                    cell.transform = .identity
                }
            }
        }

        // MARK: Reordering

        func collectionView(
            _ collectionView: UICollectionView,
            itemsForBeginning session: UIDragSession,
            at indexPath: IndexPath
        ) -> [UIDragItem] {
            guard let id = dataSource.itemIdentifier(for: indexPath), rowsByID[id]?.canReorder == true else { return [] }
            let item = UIDragItem(itemProvider: NSItemProvider(object: id.uuidString as NSString))
            item.localObject = id
            session.localContext = id
            return [item]
        }

        func collectionView(_ collectionView: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
            true
        }

        func collectionView(_ collectionView: UICollectionView, dragPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
            previewParameters(at: indexPath)
        }

        func collectionView(_ collectionView: UICollectionView, dropPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
            previewParameters(at: indexPath)
        }

        private func previewParameters(at indexPath: IndexPath) -> UIDragPreviewParameters? {
            guard let cell = collectionView.cellForItem(at: indexPath) else { return nil }
            let parameters = UIDragPreviewParameters()
            parameters.backgroundColor = darkTheme.secondaryUIColor
            parameters.visiblePath = UIBezierPath(roundedRect: cell.bounds.insetBy(dx: QueueRowContent.liftInset, dy: 0), cornerRadius: QueueRowContent.liftCornerRadius)
            return parameters
        }

        func collectionView(_ collectionView: UICollectionView, canHandle session: UIDropSession) -> Bool {
            session.localDragSession?.localContext is UUID
        }

        /// Keeps a dragged game inside the ranked section.
        func collectionView(
            _ collectionView: UICollectionView,
            dropSessionDidUpdate session: UIDropSession,
            withDestinationIndexPath destinationIndexPath: IndexPath?
        ) -> UICollectionViewDropProposal {
            guard let destinationIndexPath, isReadySection(destinationIndexPath.section) else {
                return UICollectionViewDropProposal(operation: .cancel)
            }
            return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
        }

        func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
            guard let item = coordinator.items.first,
                  let source = item.sourceIndexPath,
                  let destination = coordinator.destinationIndexPath,
                  isReadySection(destination.section),
                  let id = item.dragItem.localObject as? UUID else { return }

            var ids = dataSource.snapshot().itemIdentifiers(inSection: QueueSectionKind.ready.rawValue)
            guard let from = ids.firstIndex(of: id) else { return }
            ids.remove(at: from)
            let to = min(destination.item, ids.count)
            ids.insert(id, at: to)

            if to != from {
                applyReadyOrder(ids)
            }
            coordinator.drop(item.dragItem, toItemAt: IndexPath(item: to, section: source.section))
            if to != from {
                // Saving re-renders the tab, so let the row start settling first.
                DispatchQueue.main.async { [weak self] in self?.onReorder?(ids) }
            }
        }

        private func isReadySection(_ section: Int) -> Bool {
            dataSource.sectionIdentifier(for: section) == QueueSectionKind.ready.rawValue
        }

        /// Shows the new order and numbers before the store saves it.
        private func applyReadyOrder(_ ids: [UUID]) {
            var changedIDs: [UUID] = []
            for (index, id) in ids.enumerated() {
                guard let row = rowsByID[id], row.rank != index + 1 else { continue }
                rowsByID[id] = row.withRank(index + 1)
                changedIDs.append(id)
            }
            let moved = Set(ids)
            orderedIDs = ids + orderedIDs.filter { !moved.contains($0) }

            var snapshot = dataSource.snapshot()
            snapshot.deleteItems(ids)
            snapshot.appendItems(ids, toSection: QueueSectionKind.ready.rawValue)
            snapshot.reconfigureItems(changedIDs)
            dataSource.apply(snapshot, animatingDifferences: !UIAccessibility.isReduceMotionEnabled)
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
                var actions: [UIAction] = []
                if row.rank != nil {
                    actions.append(
                        UIAction(title: "Start Playing", image: UIImage(systemName: "play.fill")) { [weak self] _ in
                            self?.onStartPlaying?(id)
                        }
                    )
                }
                if let rank = row.rank, rank > 1 {
                    actions.append(
                        UIAction(title: "Move to Top", image: UIImage(systemName: "arrow.up.to.line")) { [weak self] _ in
                            self?.onMoveToTop?(id)
                        }
                    )
                }
                let deleteAction = UIAction(
                    title: "Delete Game",
                    image: UIImage(systemName: "trash"),
                    attributes: .destructive
                ) { [weak self] _ in
                    self?.onDelete?(id)
                }
                let topMenu = UIMenu(options: .displayInline, children: actions)
                // A second tap, so letting go over the menu mid-drag can't delete a game.
                let deleteMenu = UIMenu(
                    title: "Delete",
                    image: UIImage(systemName: "trash"),
                    options: .destructive,
                    children: [deleteAction]
                )
                return UIMenu(children: [topMenu, deleteMenu])
            }
        }
    }
}
#endif

@MainActor
private struct QueueGridItemDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingGameID: UUID?
    @Binding var liveOrderedIDs: [UUID]?
    @Binding var lastSwapTime: Date
    let reduceMotion: Bool
    let fallbackIDs: () -> [UUID]
    let onCommit: () -> Void

    func validateDrop(info: DropInfo) -> Bool {
        draggingGameID != nil
    }

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggingGameID, draggedID != targetID else { return }
        guard Date.now.timeIntervalSince(lastSwapTime) >= 0.11 else { return }

        var ids = liveOrderedIDs ?? fallbackIDs()
        guard let fromIndex = ids.firstIndex(of: draggedID),
              let toIndex = ids.firstIndex(of: targetID),
              fromIndex != toIndex else {
            return
        }

        lastSwapTime = .now
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            ids.move(
                fromOffsets: IndexSet(integer: fromIndex),
                toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
            liveOrderedIDs = ids
        }
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        onCommit()
        return true
    }
}

@MainActor
private struct QueueGridContainerDropDelegate: DropDelegate {
    @Binding var draggingGameID: UUID?
    let onCommit: () -> Void

    func validateDrop(info: DropInfo) -> Bool {
        draggingGameID != nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        onCommit()
        return true
    }
}
