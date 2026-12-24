import SwiftData
import SwiftUI

/// What is being added. A reference type, so pushed screens always read the current values.
@MainActor
@Observable
private final class AddGameDraft {
    var selectedMatch: IGDBGameMetadata?
    var igdbId: Int?
    var ttbHastilySeconds: Int?
    var ttbNormallySeconds: Int?
    var ttbCompletelySeconds: Int?
    var preferredTTBMode: TimeToBeatMode = .normally
    var title: String = ""
    var status: GameStatus = .queued
    var developer: String = ""
    var genres: String = ""
    var releaseYearText: String = ""
    var summary: String = ""
    var ttbHoursText: String = ""
    var initialHoursText: String = ""
    var coverURLText: String = ""
    var hasReleaseDate: Bool = false
    var releaseDate: Date = Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now
}

struct AddGameSheet: View {
    private enum Step: Hashable {
        case details
    }

    /// The room for the chosen game: the size inside the safe area, and the safe area around it. The keyboard does not count.
    private struct Canvas: Equatable {
        var size: CGSize = .zero
        var insets = EdgeInsets()

        var fullWidth: CGFloat { size.width + insets.leading + insets.trailing }
        var fullHeight: CGFloat { size.height + insets.top + insets.bottom }

        /// On a closed Duo the buttons stand down one side, so the row at the top holds only the sheet's title.
        var hasSideBar: Bool { max(insets.leading, insets.trailing) > 40 }

        /// The chosen game shows no title, so it takes that row.
        var clearingTitleRow: Canvas {
            guard hasSideBar else { return self }
            var canvas = self
            canvas.size.height += insets.top
            canvas.insets.top = 0
            return canvas
        }
    }

    /// Sizes for the chosen game. Wider than tall: the whole cover fills the leading side and the rest stands beside it.
    /// Otherwise: a centered cover with everything under it.
    private struct ChosenLayout {
        let isSide: Bool
        /// A closed Duo, or another phone.
        let isSmall: Bool
        /// The hours field and Add share a row, which leaves more height for the cover.
        let sharesRow: Bool
        let coverWidth: CGFloat
        let margin: CGFloat
        let columnWidth: CGFloat
        /// Largest first, with the number of lines allowed at each size.
        let titles: [(size: CGFloat, lines: Int)]

        init(_ canvas: Canvas, hasMedia: Bool) {
            let width = canvas.fullWidth, height = canvas.fullHeight
            isSide = width > height

            if isSide {
                isSmall = height < 560
                sharesRow = isSmall || hasMedia
                margin = isSmall ? 20 : 28
                coverWidth = height * 2 / 3
                let trailing = canvas.insets.trailing > 0 ? canvas.insets.trailing + 10 : isSmall ? 16 : 28
                columnWidth = width - canvas.insets.leading - coverWidth - margin - trailing
                titles = switch (isSmall, hasMedia) {
                case (true, false): [(37, 2), (32, 3), (27, 4)]
                case (false, false): [(46, 2), (42, 3), (36, 4), (31, 5)]
                // The pictures take the room of the larger sizes.
                case (true, true): [(32, 2), (27, 3)]
                case (false, true): [(40, 2), (36, 2), (30, 3), (26, 4)]
                }
            } else {
                isSmall = width < 540
                sharesRow = true
                margin = isSmall ? 20 : 32
                // Controls down the trailing edge, as on a closed Duo, stand beside a centered cover.
                #if os(macOS)
                // Clear of the Back and pencil buttons, which share the cover's top edge.
                let sideRoom = 16 + AddCornerButton.size + 12
                #else
                let sideRoom = canvas.insets.trailing > 40 ? canvas.insets.trailing + 12 : margin
                #endif
                coverWidth = min(520, width - sideRoom * 2)
                columnWidth = min(640, width - margin * 2)
                titles = isSmall
                    ? hasMedia ? [(39, 1), (34, 1), (29, 2), (26, 3)] : [(39, 1), (34, 2), (29, 3)]
                    : [(54, 1), (46, 2), (38, 3)]
            }
        }
    }

    #if os(iOS)
    /// Wide enough for a full-height cover beside the controls. The system trims it to the screen.
    /// iPhone needs `SheetWidthFollowsSizing` too.
    struct WideSizing: PresentationSizing {
        let isPad: Bool
        var width: CGFloat = 780
        var padHeight: CGFloat = 660

        func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
            ProposedViewSize(width: width, height: isPad ? padHeight : .infinity)
        }
    }
    #endif

    let initialStatus: GameStatus

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var path: [Step] = []
    @State private var isIGDBConfigured: Bool
    @FocusState private var isSearchFocused: Bool
    @FocusState private var isHoursFocused: Bool
    @Namespace private var coverNamespace

    // The chosen game lives over the wall; `chosenID` mounts it and `isOpen` animates it.
    @State private var chosenID: Int?
    @State private var isOpen = false
    /// The flying cover leaves with the tile's badge and fades it out; the tile fades its own back in.
    @State private var departingBadge: GameStatus?
    @State private var hidesDepartingBadge = false
    @State private var backdrop: (image: PlatformImage, tone: CoverTone)?
    @State private var isAdding = false
    /// Nil until IGDB has said what there is.
    @State private var media: DetailMedia?
    @State private var mediaImages: [DetailMedia.Item: PlatformImage] = [:]
    @State private var canvas = Canvas()
    /// The widest line of the chosen game's title or byline.
    @State private var headingWidth: CGFloat = 0

    // Search state
    @State private var searchQuery = ""
    @State private var searchResults: [IGDBGameMetadata] = []
    @State private var popularGames = PopularGames.recent
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var searchError: String?
    @State private var searchRetryToken = 0

    @State private var draft = AddGameDraft()

    private var selectedMatch: IGDBGameMetadata? {
        get { draft.selectedMatch }
        nonmutating set { draft.selectedMatch = newValue }
    }
    private var igdbId: Int? {
        get { draft.igdbId }
        nonmutating set { draft.igdbId = newValue }
    }
    private var ttbHastilySeconds: Int? {
        get { draft.ttbHastilySeconds }
        nonmutating set { draft.ttbHastilySeconds = newValue }
    }
    private var ttbNormallySeconds: Int? {
        get { draft.ttbNormallySeconds }
        nonmutating set { draft.ttbNormallySeconds = newValue }
    }
    private var ttbCompletelySeconds: Int? {
        get { draft.ttbCompletelySeconds }
        nonmutating set { draft.ttbCompletelySeconds = newValue }
    }
    private var preferredTTBMode: TimeToBeatMode {
        get { draft.preferredTTBMode }
        nonmutating set { draft.preferredTTBMode = newValue }
    }
    private var title: String {
        get { draft.title }
        nonmutating set { draft.title = newValue }
    }
    private var status: GameStatus {
        get { draft.status }
        nonmutating set { draft.status = newValue }
    }
    private var developer: String {
        get { draft.developer }
        nonmutating set { draft.developer = newValue }
    }
    private var genres: String {
        get { draft.genres }
        nonmutating set { draft.genres = newValue }
    }
    private var releaseYearText: String {
        get { draft.releaseYearText }
        nonmutating set { draft.releaseYearText = newValue }
    }
    private var summary: String {
        get { draft.summary }
        nonmutating set { draft.summary = newValue }
    }
    private var ttbHoursText: String {
        get { draft.ttbHoursText }
        nonmutating set { draft.ttbHoursText = newValue }
    }
    private var initialHoursText: String {
        get { draft.initialHoursText }
        nonmutating set { draft.initialHoursText = newValue }
    }
    private var coverURLText: String {
        get { draft.coverURLText }
        nonmutating set { draft.coverURLText = newValue }
    }
    private var hasReleaseDate: Bool {
        get { draft.hasReleaseDate }
        nonmutating set { draft.hasReleaseDate = newValue }
    }
    private var releaseDate: Date {
        get { draft.releaseDate }
        nonmutating set { draft.releaseDate = newValue }
    }

    init(initialStatus: GameStatus = .queued) {
        self.initialStatus = initialStatus
        let configured = IGDBCredentialStore.shared.resolveCredentials().source != .missing
        _isIGDBConfigured = State(initialValue: configured)
        let draft = AddGameDraft()
        draft.status = initialStatus
        _draft = State(initialValue: draft)
    }

    private var libraryStatusByIGDBID: [Int: GameStatus] {
        Dictionary(allGames.compactMap { game in game.igdbId.map { ($0, game.status) } }, uniquingKeysWith: { first, _ in first })
    }

    private var hasAnyIGDBTTB: Bool {
        ttbHastilySeconds != nil || ttbNormallySeconds != nil || ttbCompletelySeconds != nil
    }

    private var availableTTBModes: [TimeToBeatMode] {
        TimeToBeatMode.allCases.filter { ttbSeconds(for: $0) != nil }
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static let openCurve = Animation.spring(duration: 0.46, bounce: 0.12)
    private static let closeCurve = Animation.spring(duration: 0.38, bounce: 0)
    private static let slotID = -1

    var body: some View {
        root
        .presentationBackground(Color.gvBackground)
        #if os(iOS)
        .background { SheetWidthFollowsSizing().frame(width: 0, height: 0) }
        .presentationSizing(WideSizing(isPad: UIDevice.current.userInterfaceIdiom == .pad))
        #endif
        .onAppear {
            isIGDBConfigured = IGDBCredentialStore.shared.resolveCredentials().source != .missing
        }
        .task(id: "\(searchQuery)|\(searchRetryToken)") {
            await performDebouncedSearch()
        }
        .task {
            guard isIGDBConfigured else { return }
            let games = await PopularGames.load()
            guard games.map(\.id) != popularGames.map(\.id) else {
                await TrailerStore.shared.refresh(games.map(\.id))
                return
            }
            withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
                popularGames = games
            }
            await TrailerStore.shared.refresh(games.map(\.id))
        }
        .task(id: chosenID) {
            await loadBackdrop()
        }
        .task(id: chosenID) {
            await loadMedia()
        }
        .modifier(MediaCover(isActive: true))
        .sensoryFeedback(.success, trigger: isAdding) { _, adding in adding }
    }

    @ViewBuilder
    private var root: some View {
        #if os(macOS)
        macBody
            // Full height from the start, or the sheet snaps taller when the covers arrive.
            .frame(minWidth: 560, minHeight: 680, idealHeight: 1000)
        #else
        NavigationStack(path: $path) {
            Group {
                if isIGDBConfigured {
                    flowView
                } else {
                    formView
                }
            }
            .background(Color.gvBackground.ignoresSafeArea())
            .navigationTitle("Add Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        goBack()
                    } label: {
                        Label(isOpen ? "Back" : "Cancel", systemImage: isOpen ? "chevron.backward" : "xmark")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .tint(.primary)
                }
                // Faded, not emptied: without a title a closed Duo gives up its row, and the whole sheet jumps.
                ToolbarItem(placement: .principal) {
                    Text("Add Game")
                        .font(.headline)
                        .opacity(isOpen ? 0 : 1)
                        .accessibilityHidden(isOpen)
                }
                ToolbarItem(placement: .topBarTrailing) { trailingButton }
            }
            .navigationDestination(for: Step.self) { _ in
                detailsView
            }
        }
        #endif
    }

    /// Leaves Details, then the chosen game, then the sheet.
    private func goBack() {
        if !path.isEmpty {
            path = []
        } else if chosenID != nil {
            close()
        } else {
            dismiss()
        }
    }

    #if os(macOS)
    /// No NavigationStack on Mac: in a sheet it brings a title strip and a grey button bar.
    private var macBody: some View {
        ZStack {
            if isIGDBConfigured {
                flowView
                    .overlay(alignment: .top) { macCorners }
                    // Also turns off this screen's Escape and Return while Details is up.
                    .disabled(!path.isEmpty)
                    // Not disabled for a trailer or screenshot: the buttons would turn grey in view and snap back.
                    .allowsHitTesting(!coordinator.isShowingMedia)
                    .accessibilityHidden(!path.isEmpty)

                if !path.isEmpty {
                    macForm(title: "Details", backIcon: "chevron.backward", backTitle: "Back")
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                }
            } else {
                macForm(title: "Add Game", backIcon: "xmark", backTitle: "Cancel")
            }
        }
        .background(Color.gvBackground)
        .clipped()
        .animation(reduceMotion ? Motion.fade : Motion.panel, value: path)
    }

    private var macCorners: some View {
        HStack {
            AddCornerButton(
                title: isOpen ? "Back" : "Cancel",
                systemImage: isOpen ? "chevron.backward" : "xmark",
                action: goBack
            )
            .keyboardShortcut(coordinator.isShowingMedia ? nil : .cancelAction)
            Spacer()
            AddCornerButton(title: chosenID == nil ? "Add Manually" : "Edit Details", systemImage: "pencil") {
                if chosenID == nil { openManualForm() } else { path = [.details] }
            }
        }
        .padding(16)
    }

    private func macForm(title: LocalizedStringKey, backIcon: String, backTitle: LocalizedStringKey) -> some View {
        formView
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .safeAreaBar(edge: .top, spacing: 0) {
                ZStack {
                    Text(title)
                        .font(.headline)
                    HStack {
                        AddCornerButton(title: backTitle, systemImage: backIcon, action: goBack)
                            .keyboardShortcut(coordinator.isShowingMedia ? nil : .cancelAction)
                        Spacer()
                    }
                }
                .padding(16)
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                addButton
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
            }
            .background(Color.gvBackground)
    }
    #else
    @ViewBuilder
    private var trailingButton: some View {
        if isIGDBConfigured {
            Button(chosenID == nil ? "Add Manually" : "Edit Details", systemImage: "pencil") {
                if chosenID == nil { openManualForm() } else { path = [.details] }
            }
            .tint(.primary)
        } else {
            Button("Add") { saveGame() }
                .disabled(!canSave)
        }
    }
    #endif

    @ViewBuilder
    private var backdropLayer: some View {
        if chosenID != nil, let backdrop, coordinator.coverBackdropStyle != .off, !reduceTransparency {
            ChosenBackdrop(image: Image(platformImage: backdrop.image), tone: backdrop.tone)
                .opacity(isOpen ? 1 : 0)
                .transition(.opacity)
        }
    }

    /// The wall stays mounted under the chosen game, so the cover can fly out of its tile and back.
    private var flowView: some View {
        let coverRadius: CGFloat = !isOpen ? 10 : chosenLayout.isSide ? 0 : 16

        return ZStack {
            // Only fades: scaled, it would be cut at the bottom safe area and pop back at the end.
            searchView
                .opacity(isOpen ? 0 : 1)
                .allowsHitTesting(chosenID == nil)
                .accessibilityHidden(chosenID != nil)

            if let chosenID {
                backdropLayer

                chosenView
                    // Exactly the room offered: anything wider would stretch the wall behind it.
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .ignoresSafeArea(.container, edges: canvas.hasSideBar ? .top : [])
                    .allowsHitTesting(isOpen)

                CoverPosterView(
                    title: title,
                    urlString: selectedMatch?.coverURLString,
                    cornerRadius: coverRadius,
                    elevation: .subtle
                )
                // The shadow sits on a plain shape: on the art itself it is redrawn every frame.
                .background {
                    RoundedRectangle(cornerRadius: coverRadius, style: .continuous)
                        .fill(.black)
                        .shadow(color: .black.opacity(0.42), radius: 18, y: 18)
                        .opacity(isOpen ? 1 : 0)
                }
                .overlay(alignment: .topTrailing) {
                    if let departingBadge {
                        LibraryBadge(status: departingBadge)
                            .opacity(hidesDepartingBadge ? 0 : 1)
                            .accessibilityHidden(true)
                    }
                }
                .matchedGeometryEffect(id: isOpen || reduceMotion ? Self.slotID : chosenID, in: coverNamespace, isSource: false)
                .opacity(reduceMotion && !isOpen ? 0 : 1)
                .allowsHitTesting(false)
            }
        }
        // Exactly the room offered, whatever the content asks for, so measuring it cannot loop.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background {
            Color.clear
                .onGeometryChange(for: Canvas.self) { proxy in
                    Canvas(size: proxy.size, insets: proxy.safeAreaInsets)
                } action: { canvas = $0.clearingTitleRow }
                .ignoresSafeArea(.keyboard)
        }
        #if os(iOS)
        .toolbarBackgroundVisibility(isOpen ? .hidden : .automatic, for: .navigationBar)
        // Swipe from the left edge goes back, as a pushed screen would.
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onEnded { drag in
                    guard isOpen, drag.startLocation.x < 24 else { return }
                    if drag.translation.width > 80 || drag.predictedEndTranslation.width > 200 {
                        close()
                    }
                }
        )
        #endif
    }

    private var chosenLayout: ChosenLayout {
        ChosenLayout(canvas, hasMedia: hasMedia)
    }

    // MARK: - Search

    private var searchView: some View {
        searchContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .safeAreaBar(edge: .top, spacing: 0) {
                searchBar
                    #if os(macOS)
                    // Sits between the two corner buttons.
                    .padding(.horizontal, 16 + AddCornerButton.size + 12)
                    .padding(.vertical, 16)
                    #else
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    #endif
            }
            #if os(macOS)
            // Not on iOS: the keyboard would rise and drop again as the covers arrive.
            .onAppear { if searchQuery.isEmpty { isSearchFocused = true } }
            #endif
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField("Search", text: $searchQuery)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                #endif

            if isSearching {
                ProgressView()
                    .controlSize(.small)
            } else if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 16)
        #if os(macOS)
        .frame(height: AddCornerButton.size)
        #else
        .frame(height: 44)
        #endif
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    @ViewBuilder
    private var searchContent: some View {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if let searchError {
            ContentUnavailableView {
                Label("Search Failed", systemImage: "exclamationmark.triangle")
            } description: {
                Text(searchError)
            } actions: {
                Button("Retry") { searchRetryToken += 1 }
                    .buttonStyle(AddChipStyle())
            }
        } else if trimmed.count < 2 || (searchResults.isEmpty && !hasSearched) {
            if popularGames.isEmpty {
                Color.clear
            } else {
                coverWall(popularGames, header: "Popular")
            }
        } else if hasSearched && searchResults.isEmpty && !isSearching {
            VStack {
                Button("Add \"\(trimmed)\"") { openManualForm() }
                    .buttonStyle(AddChipStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            coverWall(searchResults, header: nil)
        }
    }

    private func coverWall(_ games: [IGDBGameMetadata], header: String?) -> some View {
        let statuses = libraryStatusByIGDBID
        let minimum: CGFloat = horizontalSizeClass == .regular ? 120 : 104

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let header {
                    Text(header)
                        .font(.headline)
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: minimum, maximum: 170), spacing: 14, alignment: .top)],
                    spacing: 20
                ) {
                    ForEach(games) { match in
                        Button {
                            choose(match)
                        } label: {
                            coverTile(match, libraryStatus: statuses[match.id])
                        }
                        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func coverTile(_ match: IGDBGameMetadata, libraryStatus: GameStatus?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverPosterView(
                title: match.title,
                urlString: match.coverURLString,
                cornerRadius: 10,
                elevation: .subtle
            )
            .matchedGeometryEffect(id: match.id, in: coverNamespace)
            // The flying cover stands in for this one.
            .opacity(chosenID == match.id ? 0 : 1)
            .overlay(alignment: .topTrailing) {
                if let libraryStatus {
                    LibraryBadge(status: libraryStatus)
                        .accessibilityLabel("In Library, \(libraryStatus.displayName)")
                        // Outside the hidden cover, so it fades back once the cover lands.
                        .opacity(chosenID == match.id ? 0 : 1)
                        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: chosenID)
                }
            }

            Text(match.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let year = match.releaseYear {
                Text(String(year))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Chosen Game

    private var chosenView: some View {
        let layout = chosenLayout

        return Group {
            if layout.isSide {
                sideView(layout)
            } else {
                stackedView(layout)
            }
        }
    }

    private func sideView(_ layout: ChosenLayout) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                gameHeading(layout)
                    // Gone before the keyboard pushes it under the pencil. Accessibility text scrolls by hand, so it stays.
                    .visualEffect { [fades = !dynamicTypeSize.isAccessibilitySize] content, proxy in
                        let shown = proxy.frame(in: .scrollView).maxY / max(1, proxy.size.height)
                        return content.opacity(fades ? min(1, max(0, (shown - 0.5) / 0.4)) : 1)
                    }
                Spacer(minLength: hasMedia ? 14 : 20)
                if hasMedia {
                    sideMedia(layout)
                    Spacer(minLength: 14)
                }
                statusPicker(layout)
                Spacer(minLength: hasMedia ? 14 : 20)
                if layout.sharesRow && !dynamicTypeSize.isAccessibilitySize {
                    addRow(layout)
                } else {
                    if status != .queued {
                        hoursRow
                            .modifier(Rise(isShown: isOpen, delay: 0.16, distance: 20))
                            .transition(.opacity)
                        Spacer(minLength: 20)
                    }
                    addButton
                        .modifier(Rise(isShown: isOpen, delay: 0.16, distance: 20))
                }
            }
            // With pictures the title moves up beside the pencil, which its first line stays clear of.
            .padding(.top, max(0, 30 - canvas.insets.top) + (layout.isSmall ? 0 : hasMedia ? -8 : 8))
            .padding(.bottom, max(8, 32 - canvas.insets.bottom))
            .frame(width: layout.columnWidth)
            .frame(minHeight: canvas.size.height)
        }
        .modifier(ChosenScroll(isTyping: isHoursFocused))
        .frame(width: layout.columnWidth)
        .padding(.leading, layout.coverWidth + layout.margin)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        // Placed from the top of the safe area, so the keyboard does not move it.
        .background(alignment: .topLeading) {
            coverSlot
                .frame(width: layout.coverWidth, height: canvas.fullHeight)
                .offset(y: -canvas.insets.top)
        }
    }

    private func stackedView(_ layout: ChosenLayout) -> some View {
        let top = max(4, 30 - canvas.insets.top)
        let bottom = max(8, 24 - canvas.insets.bottom)
        // What a trailing bar leaves of the column's width.
        let clearWidth = (canvas.fullWidth + layout.columnWidth) / 2 - canvas.insets.trailing
        let reachesBar = headingWidth > 2 * clearWidth - layout.columnWidth

        return ScrollView {
            CoverStack(height: canvas.size.height - top - bottom, maxCoverWidth: layout.coverWidth, minCoverHeight: hasMedia ? 230 : 270, spacing: layout.isSmall ? (hasMedia ? 16 : 18) : 24) {
                coverSlot
                gameHeading(layout)
                    // The keyboard lifts it beside the bar's buttons, so a wide one draws in to stay clear of them.
                    .scaleEffect(isHoursFocused && reachesBar ? min(1, clearWidth / layout.columnWidth) : 1, anchor: .leading)
                    .animation(Motion.resolve(Motion.panel, reduceMotion: reduceMotion), value: isHoursFocused)
                if hasMedia {
                    HStack(spacing: 8) {
                        ForEach(0..<mediaCount, id: \.self) { index in
                            mediaTile(index, ratio: 16 / 9)
                                .frame(width: (layout.columnWidth - 16) / 3)
                        }
                    }
                    .modifier(Rise(isShown: isOpen, delay: 0.14, distance: 16))
                    .transition(.opacity)
                }
                VStack(spacing: layout.isSmall ? 12 : 16) {
                    statusPicker(layout)
                    addRow(layout)
                }
            }
            .frame(width: layout.columnWidth)
            .padding(.top, top)
            .padding(.bottom, bottom)
            // Centered on the whole screen, not on what a trailing bar leaves of it.
            .frame(width: canvas.fullWidth)
            .offset(x: (canvas.insets.trailing - canvas.insets.leading) / 2)
        }
        .modifier(ChosenScroll(isTyping: isHoursFocused))
        .scrollClipDisabled()
    }

    private func statusPicker(_ layout: ChosenLayout) -> some View {
        @Bindable var draft = draft

        return AddStatusPicker(
            status: $draft.status,
            isInline: !layout.isSide && dynamicTypeSize < .accessibility1,
            alignment: layout.isSide ? .leading : .center,
            iconSize: layout.isSide && layout.isSmall ? 44 : layout.isSmall ? 46 : 50
        )
        .modifier(Rise(isShown: isOpen, delay: 0.16, distance: 20))
    }

    private func addRow(_ layout: ChosenLayout) -> some View {
        HStack(spacing: 12) {
            if status != .queued {
                hoursField(isShort: layout.isSide || dynamicTypeSize >= .xxLarge)
                    .transition(.opacity)
            }
            addButton
        }
        .modifier(Rise(isShown: isOpen, delay: 0.16, distance: 20))
    }

    // MARK: Pictures

    /// Most games have them, so their places are kept until IGDB answers.
    private var hasMedia: Bool {
        chosenID != nil && media?.items.isEmpty != true
    }

    private var mediaCount: Int { media?.items.count ?? 3 }

    /// Beside a full-height cover: the trailer over two screenshots, or a strip to swipe when the screen is short.
    @ViewBuilder
    private func sideMedia(_ layout: ChosenLayout) -> some View {
        Group {
            if layout.isSmall {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(0..<mediaCount, id: \.self) { mediaTile($0, ratio: 16 / 9).frame(width: 146) }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .mask {
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: mediaCount > 1 ? 24 : 0)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    mediaTile(0, ratio: 16 / 9, isLarge: true)
                    if mediaCount == 3 {
                        HStack(spacing: 8) {
                            mediaTile(1, ratio: 2.2)
                            mediaTile(2, ratio: 2.2)
                        }
                    }
                }
            }
        }
        .modifier(Rise(isShown: isOpen, delay: 0.14, distance: 16))
        .transition(.opacity)
    }

    @ViewBuilder
    private func mediaTile(_ index: Int, ratio: CGFloat, isLarge: Bool = false) -> some View {
        if let media, media.items.indices.contains(index) {
            let item = media.items[index]
            DetailMediaTile(
                item: item, isLarge: isLarge, ratio: ratio, image: mediaImages[item],
                all: TrailerStore.shared.media(for: chosenID)
            )
        } else {
            RoundedRectangle(cornerRadius: DetailMediaTile.cornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .aspectRatio(ratio, contentMode: .fit)
        }
    }

    private func loadMedia() async {
        guard let id = chosenID else { return }
        let store = TrailerStore.shared
        if !store.knows(id) {
            await store.refresh([id])
            // The search may still be asking about all its results.
            for _ in 0..<40 where !store.knows(id) {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
            }
        }
        guard !Task.isCancelled else { return }
        let found = store.media(for: id)
        var known = DetailMedia(trailers: found.trailers, screenshots: found.screenshots)
        async let titles: Void = store.refreshTitles(found.trailers, game: title)
        let images = await known.loadImages()
        guard !Task.isCancelled else { return }
        // A picture that could not load leaves no empty box behind.
        known.keep { images[$0] != nil }
        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
            media = known
            mediaImages = images
        }
        // So the player opens with its pictures in place.
        for trailer in found.trailers { await trailer.loadThumbnail() }
        await titles
    }

    /// Where the flying cover lands.
    private var coverSlot: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .matchedGeometryEffect(id: Self.slotID, in: coverNamespace)
    }

    private func gameHeading(_ layout: ChosenLayout) -> some View {
        VStack(alignment: layout.isSide ? .leading : .center, spacing: layout.isSmall ? 5 : 8) {
            Text(title)
                .font(.system(size: titleSize(layout), weight: .bold))
                .fixedSize(horizontal: false, vertical: true)

            if !byline.isEmpty {
                Text(byline)
                    .font(AddControl.font(layout.isSmall ? .body : .title3, mac: 18))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(layout.isSide ? .leading : .center)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { headingWidth = $0 }
        .frame(maxWidth: .infinity, alignment: layout.isSide ? .leading : .center)
        .modifier(Rise(isShown: isOpen, delay: 0.12, distance: 12))
    }

    /// The largest size that keeps every word whole and the title within its lines.
    private func titleSize(_ layout: ChosenLayout) -> CGFloat {
        let words = title.split(separator: " ").joined(separator: "\n")
        let fit = layout.titles.first { option in
            #if os(macOS)
            let font = NSFont.systemFont(ofSize: option.size, weight: .bold)
            #else
            let font = UIFont.systemFont(ofSize: option.size, weight: .bold)
            #endif
            func measure(_ text: String, width: CGFloat) -> CGSize {
                (text as NSString).boundingRect(
                    with: CGSize(width: width, height: .greatestFiniteMagnitude),
                    options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil
                ).size
            }
            // A little spare width, because Text and this measure can differ by a point.
            let width = layout.columnWidth - 4
            return measure(words, width: .greatestFiniteMagnitude).width <= width
                && measure(title, width: width).height <= measure("A", width: width).height * (CGFloat(option.lines) + 0.5)
        }
        return (fit ?? layout.titles[layout.titles.count - 1]).size
    }

    /// Studio and year, with the year held to the end of the studio's name so it never wraps alone.
    private var byline: String {
        let text = (selectedMatch?.byline ?? "").replacing(" · ", with: "\u{A0}·\u{A0}")
        guard let space = text.lastIndex(of: " ") else { return text }
        let lastWord = text[text.index(after: space)...].prefix { $0 != "\u{A0}" }
        return lastWord.count > 3 ? text : text.replacingCharacters(in: space...space, with: "\u{A0}")
    }

    private var addButton: some View {
        Button {
            // Return must not add while the chosen game is closing.
            guard chosenID == nil || isOpen else { return }
            saveGame()
        } label: {
            ZStack {
                if isAdding {
                    Image(systemName: "checkmark")
                } else {
                    Text("Add")
                }
            }
            .transition(.opacity)
        }
        .buttonStyle(AddPrimaryButtonStyle())
        .keyboardShortcut(coordinator.isShowingMedia ? nil : .defaultAction)
        .disabled(!canSave)
    }

    /// Hours in a pill that shares its row with Add.
    private func hoursField(isShort: Bool) -> some View {
        HStack(spacing: 8) {
            Text(isShort ? "Hours" : "Hours Played")
                .font(AddControl.font(.body, mac: 16).weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
            hoursInput(size: 26, alignment: .trailing)
                .frame(minWidth: 52)
        }
        .padding(.horizontal, isShort ? 16 : 20)
        .frame(minWidth: isShort ? 142 : nil, maxWidth: .infinity, minHeight: AddControl.primaryHeight)
        .background(AddControl.neutral(colorScheme), in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { isHoursFocused = true }
    }

    /// Hours on a row of its own.
    private var hoursRow: some View {
        HStack(spacing: 12) {
            Text(dynamicTypeSize.isAccessibilitySize ? "Hours" : "Hours Played")
                .font(.title3.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            hoursInput(size: 34, alignment: .center)
                .padding(.horizontal, 12)
                .frame(width: 124, height: 64)
                .background(AddControl.neutral(colorScheme), in: .capsule)
        }
        .contentShape(.rect)
        .onTapGesture { isHoursFocused = true }
    }

    private func hoursInput(size: CGFloat, alignment: TextAlignment) -> some View {
        @Bindable var draft = draft

        return TextField("0", text: $draft.initialHoursText)
            .textFieldStyle(.plain)
            .focused($isHoursFocused)
            .multilineTextAlignment(alignment)
            .font(.system(size: size, weight: .semibold))
            .monospacedDigit()
            .minimumScaleFactor(0.6)
            .accessibilityLabel("Hours Played")
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
    }

    // MARK: - Details Form

    #if os(iOS)
    private var detailsView: some View {
        formView
            .background(Color.gvBackground)
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { saveGame() }
                        .disabled(!canSave)
                }
            }
    }
    #endif

    private var formView: some View {
        @Bindable var draft = draft

        return         Form {
            Group {
            if !isIGDBConfigured {
                Section {
                    Text("Add Twitch credentials in Settings to search IGDB automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Game") {
                TextField("Title", text: $draft.title)
                Picker("Status", selection: $draft.status) {
                    ForEach(GameStatus.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
            }

            Section("Time") {
                if hasAnyIGDBTTB {
                    Picker("Time to Beat Mode", selection: $draft.preferredTTBMode) {
                        ForEach(availableTTBModes) { mode in
                            if let secs = ttbSeconds(for: mode) {
                                Text("\(mode.displayName) · \(DurationFormatter.estimatedHours(seconds: secs))")
                                    .tag(mode)
                            }
                        }
                    }
                    TextField("Custom Override (Hours)", text: $draft.ttbHoursText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                } else {
                    TextField("Estimated Hours to Beat", text: $draft.ttbHoursText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
                TextField("Hours Already Played", text: $draft.initialHoursText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
            }

            Section("Details") {
                TextField("Developer (Optional)", text: $draft.developer)
                TextField("Genres (Optional)", text: $draft.genres)
                TextField("Release Year (Optional)", text: $draft.releaseYearText)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Toggle("Track Release Date", isOn: $draft.hasReleaseDate)
                if hasReleaseDate {
                    DatePicker("Release Date", selection: $draft.releaseDate, displayedComponents: .date)
                }
                TextField("Cover Image URL (Optional)", text: $draft.coverURLText)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif
                TextField("Summary (Optional)", text: $draft.summary, axis: .vertical)
                    .lineLimit(2...6)
            }
            }
            .gvGroupedRowBackground()
        }
        .gvGroupedFormStyle()
    }

    // MARK: - Actions

    private func choose(_ match: IGDBGameMetadata) {
        guard chosenID == nil else { return }
        resetForm()
        applyMatch(match)
        isSearchFocused = false
        backdrop = nil
        media = TrailerStore.shared.knows(match.id) ? DetailMedia(igdbID: match.id) : nil
        mediaImages = media?.cachedImages ?? [:]
        departingBadge = reduceMotion ? nil : libraryStatusByIGDBID[match.id]
        hidesDepartingBadge = false
        chosenID = match.id
        // Next tick, so the slot has a frame before the cover flies to it.
        Task { @MainActor in
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.openCurve) {
                isOpen = true
            }
            withAnimation(Motion.fade) { hidesDepartingBadge = true }
        }
    }

    private func close() {
        isHoursFocused = false
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.closeCurve) {
            isOpen = false
        }
        // Timed rather than an animation completion, which a window that is not drawing never sends.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            if !isOpen { chosenID = nil }
        }
    }

    private func loadBackdrop() async {
        guard chosenID != nil,
              let image = await CoverImageCache.shared.loadImage(from: selectedMatch?.coverURLString) else { return }
        #if os(iOS)
        let cgImage = image.cgImage
        #else
        let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
        guard let cgImage else { return }
        let tone = await Task.detached { CoverTone(cgImage) }.value
        guard !Task.isCancelled, let tone else { return }
        withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
            backdrop = (image, tone)
        }
    }

    private func openManualForm() {
        resetForm()
        title = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        isSearchFocused = false
        path = [.details]
    }

    private func resetForm() {
        clearSelectedMatch()
        title = ""
        status = initialStatus
        developer = ""
        genres = ""
        releaseYearText = ""
        summary = ""
        ttbHoursText = ""
        initialHoursText = ""
        coverURLText = ""
        hasReleaseDate = false
    }

    private func performDebouncedSearch() async {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            isSearching = false
            hasSearched = false
            searchResults = []
            searchError = nil
            return
        }

        searchError = nil
        do {
            try await Task.sleep(for: .milliseconds(350))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }

        isSearching = true
        defer {
            if !Task.isCancelled {
                isSearching = false
            }
        }

        do {
            let matches = try await IGDBClient.shared.searchGames(query: trimmed)
            guard !Task.isCancelled else { return }
            searchResults = matches
            hasSearched = true
            searchError = nil
            // Before one is tapped, so its page opens with its pictures' places known.
            Task { await TrailerStore.shared.refresh(matches.map(\.id)) }
        } catch is CancellationError {
            return
        } catch let error as IGDBError where error == .missingCredentials {
            guard !Task.isCancelled else { return }
            isIGDBConfigured = false
            path = []
        } catch {
            guard !Task.isCancelled else { return }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            searchError = error.localizedDescription
            hasSearched = true
        }
    }

    private func applyMatch(_ match: IGDBGameMetadata) {
        selectedMatch = match
        igdbId = match.id
        title = match.title
        developer = match.developer
        genres = match.genres
        summary = match.summary
        coverURLText = match.coverURLString ?? ""
        releaseYearText = match.releaseYear.map(String.init) ?? ""

        if let date = match.releaseDate {
            hasReleaseDate = true
            releaseDate = date
        } else {
            hasReleaseDate = false
        }

        ttbHastilySeconds = match.ttbHastilySeconds
        ttbNormallySeconds = match.ttbNormallySeconds
        ttbCompletelySeconds = match.ttbCompletelySeconds
        ttbHoursText = ""

        if match.ttbNormallySeconds != nil {
            preferredTTBMode = .normally
        } else if match.ttbHastilySeconds != nil {
            preferredTTBMode = .hastily
        } else if match.ttbCompletelySeconds != nil {
            preferredTTBMode = .completely
        } else {
            preferredTTBMode = .normally
        }
    }

    private func clearSelectedMatch() {
        selectedMatch = nil
        igdbId = nil
        ttbHastilySeconds = nil
        ttbNormallySeconds = nil
        ttbCompletelySeconds = nil
        preferredTTBMode = .normally
    }

    private func ttbSeconds(for mode: TimeToBeatMode) -> Int? {
        switch mode {
        case .hastily: ttbHastilySeconds
        case .normally: ttbNormallySeconds
        case .completely: ttbCompletelySeconds
        }
    }

    private func saveGame() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, !isAdding else { return }

        let nextQueueOrder = (allGames.filter { $0.status == .queued }.map(\.queueOrder).max() ?? -1) + 1
        let parsedTTB = Double(ttbHoursText.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? Int(($0 * 3600).rounded()) : nil }
        let parsedPlayed = Double(initialHoursText.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? Int(($0 * 3600).rounded()) : nil } ?? 0
        let parsedYear = Int(releaseYearText.trimmingCharacters(in: .whitespaces))
        let trimmedCover = coverURLText.trimmingCharacters(in: .whitespacesAndNewlines)

        let entry = GameEntry(
            igdbId: igdbId,
            title: trimmedTitle,
            status: status,
            releaseYear: parsedYear ?? (hasReleaseDate ? Calendar.current.component(.year, from: releaseDate) : nil),
            releaseDate: hasReleaseDate ? releaseDate : nil,
            developer: developer.trimmingCharacters(in: .whitespacesAndNewlines),
            genres: genres.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            coverURLString: trimmedCover.isEmpty ? nil : trimmedCover,
            ttbHastilySeconds: ttbHastilySeconds,
            ttbNormallySeconds: ttbNormallySeconds,
            ttbCompletelySeconds: ttbCompletelySeconds,
            ttbCustomSeconds: parsedTTB,
            preferredTTBMode: preferredTTBMode,
            manualPlaytimeAdjustmentSeconds: parsedPlayed,
            queueOrder: status == .queued ? nextQueueOrder : 0,
            startedAt: (status == .playing || status == .completed || parsedPlayed > 0) ? .now : nil,
            finishedAt: status == .completed ? .now : nil,
            lastPlayedAt: (status == .playing || parsedPlayed > 0) ? .now : nil
        )

        modelContext.insert(entry)
        try? modelContext.save()

        if let coverURL = entry.coverURLString {
            CoverImageCache.shared.prefetch(urlStrings: [coverURL])
        }
        SharedModelContainer.reloadWidgets()
        // RootView plays the landing once the sheet is gone.
        coordinator.pendingLandingID = entry.id
        withAnimation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion)) {
            isAdding = true
        }
        // Long enough to see the checkmark.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(280))
            dismiss()
        }
    }
}

/// Recently released games people are rating, for the empty search screen. Kept for a day.
@MainActor
private enum PopularGames {
    private static var cached: (games: [IGDBGameMetadata], date: Date)?

    static var recent: [IGDBGameMetadata] {
        cached?.games ?? []
    }

    static func load() async -> [IGDBGameMetadata] {
        if let cached, Date.now.timeIntervalSince(cached.date) < 86_400 {
            return cached.games
        }
        guard let games = try? await IGDBClient.shared.popularGames(), !games.isEmpty else {
            return cached?.games ?? []
        }
        await loadFirstCovers(of: games)
        cached = (games, .now)
        return games
    }

    /// So the wall appears whole. On a slow connection it stops waiting and the rest fade in.
    private static func loadFirstCovers(of games: [IGDBGameMetadata]) async {
        let covers = Task {
            await withTaskGroup(of: Void.self) { group in
                for game in games.prefix(24) {
                    group.addTask { _ = await CoverImageCache.shared.loadImage(from: game.coverURLString) }
                }
            }
        }
        let limit = Task {
            try? await Task.sleep(for: .seconds(1.5))
            covers.cancel()
        }
        await covers.value
        limit.cancel()
    }
}

/// Text and controls of the chosen game fade and rise after the cover, and leave at once.
private struct Rise: ViewModifier {
    let isShown: Bool
    let delay: Double
    let distance: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : distance)
            .animation(isShown ? .easeOut(duration: 0.26).delay(delay) : .easeOut(duration: 0.12), value: isShown)
    }
}

/// How much to veil a cover so text over it stays readable, and how far to push its color.
struct CoverTone: Equatable {
    var darkScrim = 0.5
    var lightScrim = 0.5
    var saturation = 1.7

    /// Call once per cover, off the main actor.
    init?(_ image: CGImage) {
        let w = 8, h = 12
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var luma: [Double] = [], red = 0.0, blue = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            luma.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
            red += r; blue += b
        }
        luma.sort()
        let low = luma[9], high = max(luma[86], 0.01)
        darkScrim = min(0.64, max(0.20, 1 - 0.36 / high))
        lightScrim = min(0.62, max(0.30, (0.66 - low) / max(0.01, 1 - low)))
        // Warm covers keep their own color, without glowing orange.
        let isWarm = (red - blue) / Double(luma.count) > 0.12
        saturation = isWarm ? 1.15 : 1.7
    }
}

struct ChosenBackdrop: View {
    let image: Image
    let tone: CoverTone
    /// For a sheet that shows the art itself above the blur: more color in light mode, less in dark.
    var continuesArt = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let width = max(size.width, size.height * 2 / 3) * 1.24
            let height = width * 1.5
            let scrim = colorScheme == .dark ? tone.darkScrim : tone.lightScrim
            let base = colorScheme == .dark ? Color.black : Color(red: 0.95, green: 0.95, blue: 0.97)
            image
                .resizable()
                .frame(width: width, height: height)
                .blur(radius: 32, opaque: true)
                // Light washes gold and orange into cream, so it keeps only a hint of color.
                .saturation(colorScheme == .dark ? tone.saturation * (continuesArt ? 0.5 : 1) : continuesArt ? tone.saturation * 0.4 : 0.3)
                // Turns what is left of sand and skin to mauve.
                .colorMultiply(continuesArt && colorScheme == .light ? Color(red: 0.86, green: 0.90, blue: 1) : .white)
                // Three quarters down the cover: art, not logo.
                .offset(x: (size.width - width) / 2, y: (size.height - height) * 0.72)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
                .drawingGroup()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: base.opacity(scrim), location: 0),
                            .init(color: base.opacity(scrim), location: 0.45),
                            .init(color: base.opacity(min(scrim + 0.14, 1)), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Scrolls only when the content does not fit. While hours are typed it stays at the end, so Add is above the keyboard too.
struct ChosenScroll: ViewModifier {
    let isTyping: Bool
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollEdgeEffectHidden(true, for: .top)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.containerSize.height - geometry.contentInsets.bottom
            } action: { _, _ in
                guard isTyping else { return }
                withAnimation(Motion.panel) { position.scrollTo(edge: .bottom) }
            }
    }
}

/// A 2:3 cover over the rest, centered. The cover takes whatever height the rest leaves, down to a size that still reads.
private struct CoverStack: Layout {
    let height: CGFloat
    let maxCoverWidth: CGFloat
    var minCoverHeight: CGFloat = 270
    let spacing: CGFloat

    private func heights(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let rest = subviews.dropFirst().map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let room = height - rest.reduce(0, +) - spacing * CGFloat(rest.count)
        return [min(maxCoverWidth * 1.5, max(minCoverHeight, room))] + rest
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? maxCoverWidth
        let heights = heights(width, subviews)
        return CGSize(width: width, height: max(height, heights.reduce(0, +) + spacing * CGFloat(heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = heights(bounds.width, subviews)
        let used = heights.reduce(0, +) + spacing * CGFloat(heights.count - 1)
        // Any height the largest cover cannot use goes evenly above and below.
        var y = bounds.minY + max(0, bounds.height - used) / 2
        for (index, height) in heights.enumerated() {
            let width = index == 0 ? height * 2 / 3 : bounds.width
            subviews[index].place(
                at: CGPoint(x: bounds.midX, y: y), anchor: .top,
                proposal: ProposedViewSize(width: width, height: height)
            )
            y += height + spacing
        }
    }
}

// MARK: - Controls

/// Three surfaces for the Add Game sheet: a quiet neutral, a white selection, and one blue.
/// Plain fills, because glass and tints grey out when a Mac window is not key.
enum AddControl {
    /// White text on this is 4.8:1. Fixed, so a system accent such as Graphite cannot turn Add grey.
    static let blue = Color(red: 0.169, green: 0.424, blue: 0.902)

    #if os(macOS)
    static let primaryHeight: CGFloat = 52
    static let chipHeight: CGFloat = 38
    #else
    static let primaryHeight: CGFloat = 56
    static let chipHeight: CGFloat = 40
    #endif

    /// The phone uses its text styles. Mac styles are too small on this sheet, so it gets sizes.
    static func font(_ style: Font.TextStyle, mac: CGFloat) -> Font {
        #if os(macOS)
        .system(size: mac)
        #else
        .system(style)
        #endif
    }

    static func neutral(_ scheme: ColorScheme, raised: Bool = false) -> Color {
        scheme == .dark ? .white.opacity(raised ? 0.20 : 0.13) : .black.opacity(raised ? 0.12 : 0.07)
    }

    /// Black in light mode, like the selected year on Timeline: white gets lost over a pale cover.
    static func selection(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white.opacity(0.92) : .black
    }

    static func onSelection(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : .white
    }
}

/// The blue Add button.
struct AddPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration)
    }

    private struct Surface: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(AddControl.font(.title3, mac: 17).weight(.semibold))
                .foregroundStyle(isEnabled ? Color.white : Color.primary.opacity(0.4))
                .frame(maxWidth: .infinity)
                .frame(minHeight: AddControl.primaryHeight)
                .background(isEnabled ? AddControl.blue : AddControl.neutral(colorScheme), in: .capsule)
                .overlay {
                    Capsule().fill(.black.opacity(configuration.isPressed ? 0.16 : isHovered && isEnabled ? 0.08 : 0))
                }
                .contentShape(.capsule)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
                .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
                .onHover { isHovered = $0 }
        }
    }
}

/// The few neutral text buttons in the sheet.
struct AddChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration)
    }

    private struct Surface: View {
        let configuration: Configuration
        @Environment(\.colorScheme) private var colorScheme
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(AddControl.font(.body, mac: 15).weight(.medium))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 14)
                .frame(height: AddControl.chipHeight)
                .background(
                    AddControl.neutral(colorScheme, raised: isHovered || configuration.isPressed),
                    in: .capsule
                )
                .contentShape(.capsule)
                .opacity(configuration.isPressed ? 0.8 : 1)
                .onHover { isHovered = $0 }
        }
    }
}

/// Five status icons. The chosen one is named: inside its own button, or above the row.
struct AddStatusPicker: View {
    @Binding var status: GameStatus
    /// Fills the row, and the chosen button stretches to hold its name.
    var isInline = false
    /// Where the name sits when it is above the icons.
    var alignment: HorizontalAlignment = .leading
    var iconSize: CGFloat = 50
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var disc

    var body: some View {
        VStack(alignment: alignment, spacing: 10) {
            if !isInline {
                Text(status.displayName)
                    .font(.system(size: 28, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
                    // The icons say it.
                    .accessibilityHidden(true)
            }

            HStack(spacing: isInline ? 8 : 0) {
                ForEach(GameStatus.allCases) { item in
                    button(item)
                    if !isInline, item != GameStatus.allCases.last {
                        Spacer(minLength: 4)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
        // The name, icons and disc move as one when hiding Hours shifts the picker.
        .geometryGroup()
        .sensoryFeedback(.selection, trigger: status)
    }

    private func button(_ item: GameStatus) -> some View {
        let isActive = status == item
        let isWide = isInline && isActive
        return Button {
            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { status = item }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 19, weight: .semibold))
                if isWide {
                    Text(item.displayName)
                        .font(.system(size: 20, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        // In once the button has room for it, out before the button has shrunk.
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(reduceMotion ? 0 : 0.1)),
                            removal: .opacity.animation(.easeOut(duration: 0.08))
                        ))
                }
            }
            .foregroundStyle(isActive ? AddControl.onSelection(colorScheme) : Color.primary.opacity(0.9))
            .padding(.horizontal, isWide ? 12 : 0)
            .frame(minWidth: iconSize, maxWidth: isWide ? .infinity : iconSize)
            .frame(height: iconSize)
            .background {
                if isInline {
                    // Fills where it stands: sliding, it would cross the other icons.
                    Capsule()
                        .fill(AddControl.selection(colorScheme))
                        .opacity(isActive ? 1 : 0)
                } else if isActive {
                    Capsule()
                        .fill(AddControl.selection(colorScheme))
                        .matchedGeometryEffect(id: "disc", in: disc)
                }
            }
            .background(AddControl.neutral(colorScheme), in: .capsule)
            .clipShape(.capsule)
            .contentShape(.capsule)
            // The name travels with its button instead of waiting where the button will end up.
            .geometryGroup()
        }
        .buttonStyle(.plain)
        .help(item.displayName)
        .accessibilityLabel(item.displayName)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        // The checkmark symbol says "selected" on its own.
        .accessibilityRemoveTraits(isActive ? [] : .isSelected)
    }
}

/// Marks a cover that is already in the library, with its status.
private struct LibraryBadge: View {
    let status: GameStatus

    var body: some View {
        Image(systemName: status.systemImage)
            // Fixed, like the circle around it.
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Color.black.opacity(0.76), in: Circle())
            .padding(6)
    }
}

#if os(macOS)
/// Round glass button for the top corners of the Mac sheet. iOS gets the same thing from its toolbar.
struct AddCornerButton: View {
    nonisolated static let size: CGFloat = 36

    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Self.size, height: Self.size)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}
#endif


#if os(iOS)
/// An iPhone sheet touches the bottom edge and there ignores its proposed width, unless its controller is told to follow it.
struct SheetWidthFollowsSizing: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            var top: UIViewController = self
            while let next = top.parent { top = next }
            guard parent != nil, let sheet = top.sheetPresentationController,
                  !sheet.widthFollowsPreferredContentSizeWhenEdgeAttached else { return }
            sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
            // Before the sheet slides in, so it does not widen on the way up.
            guard let container = sheet.containerView, top.isBeingPresented else { return }
            UIView.performWithoutAnimation {
                container.setNeedsLayout()
                container.layoutIfNeeded()
                sheet.presentedView?.frame = sheet.frameOfPresentedViewInContainerView
            }
        }
    }
}
#endif
