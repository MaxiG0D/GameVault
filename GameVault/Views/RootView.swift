import OSLog
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    private static let syncLogger = Logger(subsystem: "com.maxgariepy.GameVault", category: "Sync")
    private static let remoteChangeNotification = Notification.Name("NSPersistentStoreRemoteChangeNotification")

    @Environment(\.modelContext) private var modelContext
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme
    @Query private var allGames: [GameEntry]
    #if os(iOS)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Follows `selectedTab` with an animation, because TabView swaps its pages instantly.
    @State private var visibleTab: AppTab = .now
    #endif

    private var logTargetGame: GameEntry? {
        guard let id = coordinator.logSessionTargetID else { return nil }
        return allGames.first { $0.id == id }
    }

    private var editTargetGame: GameEntry? {
        guard let id = coordinator.editingGameID else { return nil }
        return allGames.first { $0.id == id }
    }

    @ViewBuilder
    private var mainContent: some View {
        #if os(macOS)
        switch coordinator.selectedTab {
        case .now:
            PlayingView()
        case .queue:
            QueueView()
        case .library:
            LibraryView()
        case .timeline:
            TimelineView()
        }
        #else
        @Bindable var coordinator = coordinator
        TabView(selection: $coordinator.selectedTab) {
            Tab(AppTab.now.title, systemImage: AppTab.now.systemImage, value: AppTab.now) {
                fadingPage(PlayingView(), for: .now)
            }

            Tab(AppTab.queue.title, systemImage: AppTab.queue.systemImage, value: AppTab.queue) {
                fadingPage(QueueView(), for: .queue)
            }

            Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: AppTab.library) {
                fadingPage(LibraryView(), for: .library)
            }

            Tab(AppTab.timeline.title, systemImage: AppTab.timeline.systemImage, value: AppTab.timeline) {
                fadingPage(TimelineView(), for: .timeline)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onChange(of: coordinator.selectedTab, initial: true) { _, newTab in
            withAnimation(Motion.resolve(Motion.gentle, reduceMotion: reduceMotion)) {
                visibleTab = newTab
            }
        }
        #endif
    }

    #if os(iOS)
    private func fadingPage(_ page: some View, for tab: AppTab) -> some View {
        page
            .opacity(visibleTab == tab ? 1 : 0)
            .background(Color.gvBackground.ignoresSafeArea())
    }
    #endif

    var body: some View {
        @Bindable var coordinator = coordinator

        mainContent
            .background(Color.gvBackground)
        #if os(macOS)
        .overlay {
            TrailerPlayerView(trailers: coordinator.playingTrailers, pageColorScheme: colorScheme) { coordinator.playingTrailers = [] }
        }
        #else
        .fullScreenCover(isPresented: trailerIsPresented) {
            TrailerPlayerView(trailers: coordinator.playingTrailers, pageColorScheme: colorScheme, onClosed: closeTrailer)
                .presentationBackground(.clear)
        }
        // The player fades itself in and out.
        .transaction(value: coordinator.playingTrailers.isEmpty) { $0.disablesAnimations = true }
        #endif
        .task(id: igdbIDs) {
            await TrailerStore.shared.refresh(igdbIDs)
            await DetailMedia.prefetch(igdbIDs: igdbIDs)
        }
        .task {
            drainPendingMacOpenURLs()
            SampleDataSeeder.pruneSampleGamesIfRealLibraryPresent(in: modelContext)
            prefetchWidgetCovers()
        }
        .onChange(of: allGames.count) { _, _ in
            SampleDataSeeder.pruneSampleGamesIfRealLibraryPresent(in: modelContext)
            prefetchWidgetCovers()
        }
        .onOpenURL { url in
            coordinator.handleIncomingFileURL(url, in: modelContext)
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: .gvOpenFileURLs).receive(on: DispatchQueue.main)) { _ in
            drainPendingMacOpenURLs()
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: Self.remoteChangeNotification).receive(on: DispatchQueue.main)) { _ in
            let pruned = SampleDataSeeder.pruneSampleGamesIfRealLibraryPresent(in: modelContext)
            prefetchWidgetCovers()
            SharedModelContainer.reloadWidgets()
            let currentCount = (try? modelContext.fetchCount(FetchDescriptor<GameEntry>())) ?? allGames.count
            Self.syncLogger.info("CloudKit remote change processed: totalGames=\(currentCount) prunedSamples=\(pruned)")
        }
        .fileImporter(
            isPresented: $coordinator.showingGameTrackFileImporter,
            allowedContentTypes: [.zip, .commaSeparatedText, .folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                coordinator.handleIncomingFileURL(url, in: modelContext)
            case .failure(let error):
                coordinator.importErrorMessage = error.localizedDescription
            }
        }
        .task(id: coordinator.landingGameID) {
            guard coordinator.landingGameID != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            coordinator.landingGameID = nil
        }
        .sensoryFeedback(.success, trigger: coordinator.landingGameID) { _, new in new != nil }
        .sheet(isPresented: $coordinator.showingAddGame, onDismiss: landAddedGame) {
            AddGameSheet(initialStatus: coordinator.defaultAddStatus)
                .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
        }
        #if os(iOS)
        .sheet(isPresented: $coordinator.showingSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                coordinator.showingSettings = false
                            }
                        }
                    }
            }
            .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
        }
        #endif
        .sheet(item: Binding(
            get: { coordinator.pendingImportPreview.map(RootImportPreviewWrapper.init) },
            set: { if $0 == nil { coordinator.pendingImportPreview = nil } }
        )) { wrapper in
            GameTrackImportSheet(
                preview: wrapper.preview,
                existingCount: allGames.count
            ) { result in
                let skippedNote = result.skippedCount > 0 ? ", skipped \(result.skippedCount) duplicates" : ""
                coordinator.importStatusBanner = "Imported \(result.importedCount) games and \(result.sessionsImportedCount) sessions\(skippedNote)."
            }
            .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
        }
        .sheet(isPresented: Binding(
            get: { logTargetGame != nil },
            set: { if !$0 { coordinator.logSessionTargetID = nil } }
        )) {
            if let game = logTargetGame {
                LogSessionSheet(game: game)
                    .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
            }
        }
        .sheet(isPresented: Binding(
            get: { editTargetGame != nil },
            set: { if !$0 { coordinator.editingGameID = nil } }
        )) {
            if let game = editTargetGame {
                EditGameSheet(game: game)
                    .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
            }
        }
        .alert(
            "Import Error",
            isPresented: Binding(
                get: { coordinator.importErrorMessage != nil },
                set: { if !$0 { coordinator.importErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(coordinator.importErrorMessage ?? "")
        }
    }

    private var igdbIDs: [Int] {
        allGames.compactMap(\.igdbId).sorted()
    }

    #if os(iOS)
    private var trailerIsPresented: Binding<Bool> {
        Binding(
            get: { !coordinator.playingTrailers.isEmpty },
            set: { if !$0 { closeTrailer() } }
        )
    }

    private func closeTrailer() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { coordinator.playingTrailers = [] }
    }
    #endif

    private func landAddedGame() {
        guard let id = coordinator.pendingLandingID else { return }
        coordinator.pendingLandingID = nil
        let games = (try? modelContext.fetch(FetchDescriptor<GameEntry>())) ?? allGames
        guard let game = games.first(where: { $0.id == id }) else { return }
        switch game.status {
        case .playing: coordinator.selectedTab = .now
        case .queued: coordinator.selectedTab = .queue
        case .onHold, .completed, .dropped: coordinator.selectedTab = .library
        }
        coordinator.landingGameID = id
    }

    private func drainPendingMacOpenURLs() {
        #if os(macOS)
        let urls = GameVaultAppDelegate.pendingOpenURLs
        guard !urls.isEmpty else { return }
        GameVaultAppDelegate.pendingOpenURLs.removeAll()
        for url in urls {
            coordinator.handleIncomingFileURL(url, in: modelContext)
        }
        #endif
    }

    private func prefetchWidgetCovers() {
        let games = (try? modelContext.fetch(FetchDescriptor<GameEntry>())) ?? allGames
        let playingURLs = games
            .filter { $0.status == .playing }
            .sorted { $0.heroSortDate > $1.heroSortDate }
            .prefix(3)
            .map(\.coverURLString)
        let upNextURLs = (games.readyQueue() + games.comingSoonQueue())
            .prefix(3)
            .map(\.coverURLString)
        CoverFocusStore.shared.prepare(urlStrings: Array(playingURLs) + games.map(\.coverURLString))
        let urls = Array(playingURLs) + Array(upNextURLs)
        guard !urls.isEmpty else { return }
        CoverImageCache.shared.prefetch(urlStrings: urls)
    }
}

private struct RootImportPreviewWrapper: Identifiable {
    let id = UUID()
    let preview: GameTrackImportPreview
}
