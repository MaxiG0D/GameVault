import Foundation
import SwiftData
import WidgetKit

struct WidgetGameSnapshot: Identifiable, Sendable {
    let id: UUID
    let title: String
    let platform: String
    let coverURLString: String?
    let playedSeconds: Int
    let ttbSeconds: Int?
    let progressFraction: Double?
}

struct PlayingWidgetEntry: TimelineEntry {
    let date: Date
    let activeGames: [WidgetGameSnapshot]
    let totalActiveSeconds: Int
    let upNextTitle: String?
    let upNextTTBSeconds: Int?
    let upNextCoverURL: String?
    let darkTheme: DarkTheme
    let appAppearance: AppAppearance

    static let empty = PlayingWidgetEntry(
        date: .now,
        activeGames: [],
        totalActiveSeconds: 0,
        upNextTitle: nil,
        upNextTTBSeconds: nil,
        upNextCoverURL: nil,
        darkTheme: .charcoal,
        appAppearance: .system
    )

    static let placeholder = PlayingWidgetEntry(
        date: .now,
        activeGames: [
            WidgetGameSnapshot(
                id: UUID(),
                title: "Metaphor: ReFantazio",
                platform: "PS5",
                coverURLString: nil,
                playedSeconds: Int(42.5 * 3600),
                ttbSeconds: 65 * 3600,
                progressFraction: 42.5 / 65.0
            ),
            WidgetGameSnapshot(
                id: UUID(),
                title: "Hades II",
                platform: "Steam Deck",
                coverURLString: nil,
                playedSeconds: 18 * 3600,
                ttbSeconds: 25 * 3600,
                progressFraction: 18.0 / 25.0
            ),
            WidgetGameSnapshot(
                id: UUID(),
                title: "Sekiro",
                platform: "PS5",
                coverURLString: nil,
                playedSeconds: 19 * 3600,
                ttbSeconds: 30 * 3600,
                progressFraction: 19.0 / 30.0
            )
        ],
        totalActiveSeconds: Int(79.5 * 3600),
        upNextTitle: "Hollow Knight: Silksong",
        upNextTTBSeconds: 28 * 3600,
        upNextCoverURL: nil,
        darkTheme: .charcoal,
        appAppearance: .system
    )
}

struct PlayingTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlayingWidgetEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (PlayingWidgetEntry) -> Void) {
        if context.isPreview {
            completion(.placeholder)
        } else {
            completion(loadEntry())
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlayingWidgetEntry>) -> Void) {
        let entry = loadEntry()
        let nextRefresh = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now.addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadEntry() -> PlayingWidgetEntry {
        let container = SharedModelContainer.makeContainer(enableCloudKit: false)
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<GameEntry>()
        let allGames = (try? context.fetch(descriptor)) ?? []

        let active = allGames
            .filter { $0.status == .playing }
            .sorted { $0.heroSortDate > $1.heroSortDate }

        let totalActiveSeconds = active.reduce(0) { $0 + $1.totalPlaytimeSeconds }
        let snapshots = Array(active.prefix(3)).map { game in
            WidgetGameSnapshot(
                id: game.id,
                title: game.title,
                platform: game.platform,
                coverURLString: game.coverURLString,
                playedSeconds: game.totalPlaytimeSeconds,
                ttbSeconds: game.effectiveTTBSeconds,
                progressFraction: game.progressFraction
            )
        }

        let upNext = allGames
            .filter { $0.status == .queued }
            .sorted { lhs, rhs in
                if lhs.queueOrder != rhs.queueOrder { return lhs.queueOrder < rhs.queueOrder }
                return lhs.addedAt < rhs.addedAt
            }
            .first

        return PlayingWidgetEntry(
            date: .now,
            activeGames: snapshots,
            totalActiveSeconds: totalActiveSeconds,
            upNextTitle: upNext?.title,
            upNextTTBSeconds: upNext?.isUnreleased == true ? nil : upNext?.effectiveTTBSeconds,
            upNextCoverURL: upNext?.coverURLString,
            darkTheme: DarkTheme.saved(),
            appAppearance: AppAppearance.saved()
        )
    }
}
