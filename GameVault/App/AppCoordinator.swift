import Foundation
import Observation
import OSLog
import SwiftData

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
    private static let importLogger = Logger(subsystem: "com.maxgariepy.GameVault", category: "Import")

    var selectedTab: AppTab = .now
    var selectedGameID: UUID?
    var showingAddGame = false
    /// Set by Add Game; becomes `landingGameID` after the sheet closes.
    var pendingLandingID: UUID?
    var landingGameID: UUID?
    var showingSettings = false
    var logSessionTargetID: UUID?
    var editingGameID: UUID?
    /// The trailers on screen, best first. Empty when the player is closed.
    var playingTrailers: [GameTrailer] = []
    /// The screenshot viewer, when it is open.
    var openScreenshots: OpenScreenshots?
    /// The screenshot that has left its tile for the viewer.
    var flyingScreenshot: String?
    var isShowingMedia: Bool { !playingTrailers.isEmpty || openScreenshots != nil }
    var defaultAddStatus: GameStatus = .queued
    var pendingImportPreview: GameTrackImportPreview?
    var showingGameTrackFileImporter = false
    var importStatusBanner: String?
    var importErrorMessage: String?
    var didExecuteCLIImport = false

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
            SharedModelContainer.reloadWidgets()
        }
    }

    var coverBackdropStyle: CoverBackdropStyle = CoverBackdropStyle.saved() {
        didSet {
            guard coverBackdropStyle != oldValue else { return }
            coverBackdropStyle.save()
            SharedModelContainer.reloadWidgets()
        }
    }

    func openAddGame(defaultStatus: GameStatus = .queued) {
        defaultAddStatus = defaultStatus
        showingAddGame = true
    }

    func openLogSession(for gameID: UUID) {
        logSessionTargetID = gameID
    }

    func handleIncomingFileURL(_ url: URL, in context: ModelContext) {
        do {
            let preview = try GameTrackImporter.parsePreview(from: url)
            if ProcessInfo.processInfo.arguments.contains("--import-gametrack-replace"),
               !didExecuteCLIImport {
                didExecuteCLIImport = true
                let result = try GameTrackImporter.commit(
                    preview: preview,
                    options: GameTrackImportOptions(
                        includeSteamCollection: false,
                        replaceExistingLibrary: true
                    ),
                    into: context
                )
                SampleDataSeeder.pruneSampleGamesIfRealLibraryPresent(in: context)
                SharedModelContainer.reloadWidgets()

                let allGames = (try? context.fetch(FetchDescriptor<GameEntry>())) ?? []
                let playing = allGames.filter { $0.status == .playing }.count
                let queued = allGames.filter { $0.status == .queued }.count
                let onHold = allGames.filter { $0.status == .onHold }.count
                let completed = allGames.filter { $0.status == .completed }.count
                let dropped = allGames.filter { $0.status == .dropped }.count
                Self.importLogger.info("CLI GameTrack import finished: source=\(url.lastPathComponent, privacy: .public) imported=\(result.importedCount) skipped=\(result.skippedCount) sessions=\(result.sessionsImportedCount) total=\(allGames.count) playing=\(playing) queued=\(queued) onHold=\(onHold) completed=\(completed) dropped=\(dropped)")
                importStatusBanner = "Imported \(result.importedCount) games and \(result.sessionsImportedCount) sessions."
            } else {
                pendingImportPreview = preview
            }
        } catch {
            Self.importLogger.error("Incoming file import failed for \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            importErrorMessage = error.localizedDescription
        }
    }
}
