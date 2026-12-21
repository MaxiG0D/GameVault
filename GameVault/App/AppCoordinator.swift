import Foundation
import Observation

enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case now
    case queue
    case library
    case timeline

    var id: String { rawValue }

    var title: String {
        switch self {
        case .now: "Now"
        case .queue: "Queue"
        case .library: "Library"
        case .timeline: "Timeline"
        }
    }

    var systemImage: String {
        switch self {
        case .now: "play.fill"
        case .queue: "list.bullet"
        case .library: "square.grid.2x2"
        case .timeline: "calendar"
        }
    }
}

@Observable
@MainActor
final class AppCoordinator {
    var selectedTab: AppTab = .now
    var selectedGameID: UUID?
    var showingAddGame = false
    var showingSettings = false
    var logSessionTargetID: UUID?
    var editingGameID: UUID?
    var defaultAddStatus: GameStatus = .queued

    var darkTheme: DarkTheme = DarkTheme.saved() {
        didSet {
            guard darkTheme != oldValue else { return }
            darkTheme.save()
            SharedModelContainer.reloadWidgets()
        }
    }

    var appAppearance: AppAppearance = AppAppearance.saved() {
        didSet {
            guard appAppearance != oldValue else { return }
            appAppearance.save()
        }
    }

    var detailPresentationStyle: DetailPresentationStyle = DetailPresentationStyle.saved() {
        didSet {
            guard detailPresentationStyle != oldValue else { return }
            detailPresentationStyle.save()
        }
    }

    func openAddGame(defaultStatus: GameStatus = .queued) {
        defaultAddStatus = defaultStatus
        showingAddGame = true
    }

    func openLogSession(for gameID: UUID) {
        logSessionTargetID = gameID
    }
}
