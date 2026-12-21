import OSLog
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    private static let syncLogger = Logger(subsystem: "com.maxgariepy.GameVault", category: "Sync")
    private static let remoteChangeNotification = Notification.Name("NSPersistentStoreRemoteChangeNotification")

    @Environment(\.modelContext) private var modelContext
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    private var logTargetGame: GameEntry? {
        guard let id = coordinator.logSessionTargetID else { return nil }
        return allGames.first { $0.id == id }
    }

    private var editTargetGame: GameEntry? {
        guard let id = coordinator.editingGameID else { return nil }
        return allGames.first { $0.id == id }
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        TabView(selection: $coordinator.selectedTab) {
            Tab(AppTab.now.title, systemImage: AppTab.now.systemImage, value: AppTab.now) {
                PlayingView()
            }

            Tab(AppTab.queue.title, systemImage: AppTab.queue.systemImage, value: AppTab.queue) {
                QueueView()
            }

            Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: AppTab.library) {
                LibraryView()
            }

            Tab(AppTab.timeline.title, systemImage: AppTab.timeline.systemImage, value: AppTab.timeline) {
                TimelineView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .background(Color.gvBackground)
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
        .onReceive(NotificationCenter.default.publisher(for: .gvOpenFileURLs)) { _ in
            drainPendingMacOpenURLs()
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: Self.remoteChangeNotification)) { _ in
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
        .sheet(isPresented: $coordinator.showingAddGame) {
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
        let upNextURLs = games
            .filter { $0.status == .queued }
            .sorted { lhs, rhs in
                if lhs.queueOrder != rhs.queueOrder { return lhs.queueOrder < rhs.queueOrder }
                return lhs.addedAt < rhs.addedAt
            }
            .prefix(3)
            .map(\.coverURLString)
        let urls = Array(playingURLs) + Array(upNextURLs)
        guard !urls.isEmpty else { return }
        CoverImageCache.shared.prefetch(urlStrings: urls)
    }
}

private struct RootImportPreviewWrapper: Identifiable {
    let id = UUID()
    let preview: GameTrackImportPreview
}
