import SwiftData
import SwiftUI

@main
struct GameVaultApp: App {
    private let container: ModelContainer
    @State private var coordinator = AppCoordinator()

    init() {
        let modelContainer = SharedModelContainer.makeContainer()
        SampleDataSeeder.seedIfNeeded(in: modelContainer.mainContext)
        self.container = modelContainer
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(coordinator)
                .environment(\.gvDarkTheme, coordinator.darkTheme)
                .preferredColorScheme(coordinator.appAppearance.colorScheme)
                .modelContainer(container)
                .tint(.accentColor)
                .task {
                    await AppIconChoice.restore()
                }
        }
        #if os(macOS)
        .defaultSize(width: 1080, height: 700)
        #endif
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Game…") {
                    coordinator.openAddGame(defaultStatus: coordinator.selectedTab == .now ? .playing : .queued)
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Log Session…") {
                    if let id = coordinator.selectedGameID {
                        coordinator.openLogSession(for: id)
                    }
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(coordinator.selectedGameID == nil)
            }
        }

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(coordinator)
                .environment(\.gvDarkTheme, coordinator.darkTheme)
                .preferredColorScheme(coordinator.appAppearance.colorScheme)
                .modelContainer(container)
                .frame(minWidth: 460, minHeight: 380)
        }
        #endif
    }
}
