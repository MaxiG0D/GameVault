import SwiftData
import SwiftUI
#if os(macOS)
import AppKit
#endif

extension Notification.Name {
    static let gvOpenFileURLs = Notification.Name("com.maxgariepy.GameVault.openFileURLs")
}

#if os(macOS)
@MainActor
final class GameVaultAppDelegate: NSObject, NSApplicationDelegate {
    static var pendingOpenURLs: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        Self.pendingOpenURLs.append(contentsOf: urls)
        NotificationCenter.default.post(name: .gvOpenFileURLs, object: nil, userInfo: ["urls": urls])
    }
}
#endif

@main
struct GameVaultApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(GameVaultAppDelegate.self) private var appDelegate
    #endif

    private static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private let container: ModelContainer
    @State private var coordinator = AppCoordinator()

    init() {
        if Self.isRunningUnitTests {
            self.container = SharedModelContainer.makeContainer(inMemory: true, enableCloudKit: false)
        } else {
            let modelContainer = SharedModelContainer.makeContainer()
            SampleDataSeeder.seedIfNeeded(in: modelContainer.mainContext)
            self.container = modelContainer
        }
    }

    var body: some Scene {
        WindowGroup {
            if Self.isRunningUnitTests {
                Color.clear
                    .frame(width: 1, height: 1)
            } else {
                RootView()
                    .environment(coordinator)
                    .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
                    .modelContainer(container)
                    .tint(.accentColor)
                    #if os(macOS)
                    .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                    #endif
                    .task {
                        await AppIconChoice.restore()
                    }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1080, height: 700)
        .windowToolbarStyle(.unified(showsTitle: false))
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

                Button("Edit Details…") {
                    if let id = coordinator.selectedGameID {
                        coordinator.editingGameID = id
                    }
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(coordinator.selectedGameID == nil)

                Divider()

                Button("Import from GameTrack…") {
                    coordinator.showingGameTrackFileImporter = true
                }
                .keyboardShortcut("i", modifiers: .command)
            }

            CommandMenu("Navigate") {
                Button("Now") {
                    coordinator.selectedTab = .now
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Queue") {
                    coordinator.selectedTab = .queue
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Library") {
                    coordinator.selectedTab = .library
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("Timeline") {
                    coordinator.selectedTab = .timeline
                }
                .keyboardShortcut("4", modifiers: .command)
            }

            #if os(iOS)
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    coordinator.showingSettings = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            #endif
        }

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(coordinator)
                .gvThemeEnvironment(appearance: coordinator.appAppearance, darkTheme: coordinator.darkTheme)
                .modelContainer(container)
                .frame(minWidth: 460, minHeight: 380)
        }
        #endif
    }
}
