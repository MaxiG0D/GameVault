import SwiftData
import SwiftUI

struct RootView: View {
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
        .sheet(isPresented: $coordinator.showingAddGame) {
            AddGameSheet(initialStatus: coordinator.defaultAddStatus)
                .environment(\.gvDarkTheme, coordinator.darkTheme)
                .preferredColorScheme(coordinator.appAppearance.colorScheme)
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
            .environment(\.gvDarkTheme, coordinator.darkTheme)
            .preferredColorScheme(coordinator.appAppearance.colorScheme)
        }
        #endif
        .sheet(isPresented: Binding(
            get: { logTargetGame != nil },
            set: { if !$0 { coordinator.logSessionTargetID = nil } }
        )) {
            if let game = logTargetGame {
                LogSessionSheet(game: game)
                    .environment(\.gvDarkTheme, coordinator.darkTheme)
                    .preferredColorScheme(coordinator.appAppearance.colorScheme)
            }
        }
        .sheet(isPresented: Binding(
            get: { editTargetGame != nil },
            set: { if !$0 { coordinator.editingGameID = nil } }
        )) {
            if let game = editTargetGame {
                EditGameSheet(game: game)
                    .environment(\.gvDarkTheme, coordinator.darkTheme)
                    .preferredColorScheme(coordinator.appAppearance.colorScheme)
            }
        }
    }
}
