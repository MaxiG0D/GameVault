#if os(macOS)
import Combine
import Sparkle
import SwiftUI

/// Handles macOS updates via Sparkle using `SUFeedURL` and `SUPublicEDKey` from Info.plist.
/// Stays inactive when `SUPublicEDKey` is empty (for example, local forks or unsigned builds)
/// or while unit tests are running.
@MainActor
final class Updater: ObservableObject {
    @Published private(set) var canCheck = false
    @Published var automaticallyChecksForUpdates: Bool {
        didSet {
            if isConfigured && controller.updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates {
                controller.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            }
        }
    }

    let isConfigured: Bool
    private let controller: SPUStandardUpdaterController
    private var cancellables: Set<AnyCancellable> = []

    init(enabled: Bool = true) {
        let key = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldStart = enabled && !key.isEmpty
        self.isConfigured = shouldStart
        let controller = SPUStandardUpdaterController(
            startingUpdater: shouldStart,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        self.automaticallyChecksForUpdates = shouldStart ? controller.updater.automaticallyChecksForUpdates : false

        if shouldStart {
            controller.updater.publisher(for: \.canCheckForUpdates)
                .receive(on: DispatchQueue.main)
                .assign(to: &$canCheck)
            controller.updater.publisher(for: \.automaticallyChecksForUpdates)
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] value in
                    guard let self, self.automaticallyChecksForUpdates != value else { return }
                    self.automaticallyChecksForUpdates = value
                }
                .store(in: &cancellables)
        }
    }

    func check() {
        guard isConfigured else { return }
        controller.checkForUpdates(nil)
    }
}

struct UpdateCommands: Commands {
    @ObservedObject var updater: Updater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…", action: updater.check)
                .disabled(!updater.canCheck)
        }
    }
}
#endif
