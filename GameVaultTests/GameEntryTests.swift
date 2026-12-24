import Foundation
import SwiftData
import Testing
@testable import GameVault

@MainActor
struct GameEntryTests {
    @Test func playtimeCombinesAdjustmentAndSessions() throws {
        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        let game = GameEntry(
            title: "Metaphor: ReFantazio",
            platform: "PS5",
            status: .playing,
            manualPlaytimeAdjustmentSeconds: 10 * 3600
        )
        context.insert(game)
        game.logSession(durationSeconds: 90 * 60, note: "Dungeon", in: context)
        game.logSession(durationSeconds: 30 * 60, note: "Bonds", in: context)

        #expect(game.sessionPlaytimeSeconds == 2 * 3600)
        #expect(game.totalPlaytimeSeconds == 12 * 3600)

        game.setTotalPlaytime(seconds: 15 * 3600)
        #expect(game.totalPlaytimeSeconds == 15 * 3600)
        #expect(game.manualPlaytimeAdjustmentSeconds == 13 * 3600)
    }

    @Test func loggingSessionPromotesGameToHero() throws {
        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        let older = Date.now.addingTimeInterval(-3 * 86_400)
        let newer = Date.now.addingTimeInterval(-86_400)

        let gameA = GameEntry(title: "Game A", status: .playing, lastPlayedAt: newer)
        let gameB = GameEntry(title: "Game B", status: .playing, lastPlayedAt: older)
        context.insert(gameA)
        context.insert(gameB)

        let beforeSort = [gameA, gameB].sorted { $0.heroSortDate > $1.heroSortDate }
        #expect(beforeSort.first?.title == "Game A")

        gameB.logSession(durationSeconds: 1800, date: .now, in: context)
        let afterSort = [gameA, gameB].sorted { $0.heroSortDate > $1.heroSortDate }
        #expect(afterSort.first?.title == "Game B")
    }

    @Test func timeToBeatOverrideAndProgressClamping() {
        let game = GameEntry(
            title: "Hades II",
            status: .playing,
            ttbHastilySeconds: 15 * 3600,
            ttbNormallySeconds: 25 * 3600,
            ttbCompletelySeconds: 60 * 3600,
            preferredTTBMode: .normally,
            manualPlaytimeAdjustmentSeconds: 12 * 3600
        )

        #expect(game.effectiveTTBSeconds == 25 * 3600)
        #expect(game.progressFraction == 0.48)

        game.preferredTTBMode = .completely
        #expect(game.effectiveTTBSeconds == 60 * 3600)
        #expect(game.progressFraction == 0.2)

        game.ttbCustomSeconds = 10 * 3600
        #expect(game.effectiveTTBSeconds == 10 * 3600)
        #expect(game.progressFraction == 1.0)
    }

    @Test func statusTransitionsAndUnreleasedFlag() {
        let futureDate = Calendar.current.date(byAdding: .month, value: 6, to: .now)!
        let game = GameEntry(
            title: "Upcoming Title",
            status: .queued,
            releaseDate: futureDate,
            queueOrder: 2
        )
        #expect(game.isUnreleased == true)

        game.transitionStatus(to: .playing, nextQueueOrder: 0)
        #expect(game.status == .playing)
        #expect(game.startedAt != nil)
        #expect(game.lastPlayedAt != nil)
        #expect(game.finishedAt == nil)

        game.transitionStatus(to: .completed, nextQueueOrder: 0)
        #expect(game.status == .completed)
        #expect(game.finishedAt != nil)

        game.transitionStatus(to: .queued, nextQueueOrder: 5)
        #expect(game.status == .queued)
        #expect(game.queueOrder == 5)
        #expect(game.finishedAt == nil)
    }

    @Test func timelineActivityDateMatchesCorrectYear() throws {
        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let calendar = Calendar.current

        let jan2025 = calendar.date(from: DateComponents(year: 2025, month: 1, day: 15))!
        let oct2026 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 20))!
        let may2026 = calendar.date(from: DateComponents(year: 2026, month: 5, day: 5))!

        let game = GameEntry(
            title: "Long RPG",
            status: .completed,
            startedAt: jan2025,
            finishedAt: oct2026
        )
        context.insert(game)
        game.logSession(durationSeconds: 3600, date: may2026, in: context)

        #expect(game.activityDate(inYear: 2026, calendar: calendar) == oct2026)
        #expect(game.activityDate(inYear: 2025, calendar: calendar) == jan2025)
        #expect(game.activityDate(inYear: 2024, calendar: calendar) == nil)
        #expect(game.allActivityYears(calendar: calendar) == Set([2025, 2026]))
    }

    @Test func ratingClampsToOneThroughTen() {
        let game = GameEntry(title: "Test")
        game.setRating(14)
        #expect(game.rating == 10)
        game.setRating(0)
        #expect(game.rating == 1)
        game.setRating(nil)
        #expect(game.rating == nil)
    }

    @Test func releaseCountdownComputesCalendarDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12, minute: 0))!
        let tomorrowEarly = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 0, minute: 1))!
        let in42Days = calendar.date(from: DateComponents(year: 2027, month: 2, day: 1, hour: 9, minute: 0))!
        let laterToday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 59))!
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12, minute: 0))!

        let tomorrowGame = GameEntry(title: "Tomorrow", releaseDate: tomorrowEarly)
        #expect(tomorrowGame.daysUntilRelease(from: now, calendar: calendar) == 1)
        #expect(DurationFormatter.releaseCountdown(days: 1) == "1 day")

        let futureGame = GameEntry(title: "Future", releaseDate: in42Days)
        #expect(futureGame.daysUntilRelease(from: now, calendar: calendar) == 42)
        #expect(DurationFormatter.releaseCountdown(days: 42) == "42 days")

        #expect(GameEntry(title: "Today", releaseDate: laterToday).daysUntilRelease(from: now, calendar: calendar) == nil)
        #expect(GameEntry(title: "Past", releaseDate: yesterday).daysUntilRelease(from: now, calendar: calendar) == nil)
        #expect(GameEntry(title: "TBA", releaseDate: nil).daysUntilRelease(from: now, calendar: calendar) == nil)
    }

    private func queued(_ title: String, _ order: Int, releasesInDays days: Int? = nil) -> GameEntry {
        GameEntry(
            title: title,
            status: .queued,
            releaseDate: days.map { Date.now.addingTimeInterval(Double($0) * 86_400) },
            queueOrder: order
        )
    }

    @Test func queueSplitsReleasedFromUpcoming() {
        let games = [
            queued("Later", 0, releasesInDays: 90), queued("A", 1), queued("Sooner", 2, releasesInDays: 5),
            queued("Out", 3, releasesInDays: -10), GameEntry(title: "Playing", status: .playing)
        ]
        #expect(games.readyQueue().map(\.title) == ["A", "Out"])
        #expect(games.comingSoonQueue().map(\.title) == ["Sooner", "Later"])
    }

    @Test func reorderingKeepsUpcomingGamesInTheirSlot() {
        let a = queued("A", 0), soon = queued("Soon", 1, releasesInDays: 5), b = queued("B", 2), c = queued("C", 3)
        let games = [a, soon, b, c]
        games.applyReadyQueueOrder([c.id, a.id])
        #expect(games.queuedByPriority().map(\.title) == ["C", "Soon", "A", "B"])
        #expect(games.map(\.queueOrder) == [2, 1, 3, 0])
    }

    @Test func sessionsOfOneDayMakeOneEntry() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        func session(_ day: Int, _ hour: Int, _ seconds: Int, _ note: String = "") -> PlaySession {
            let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
            return PlaySession(date: date, durationSeconds: seconds, note: note)
        }
        let days = [session(22, 23, 3600, "Boss"), session(22, 0, 1800, " "), session(21, 23, 900, "Intro")]
            .groupedByDay(calendar: calendar)
        #expect(days.map(\.sessions.count) == [2, 1])
        #expect(days.map(\.durationSeconds) == [5400, 900])
        #expect(days.map(\.notes) == ["Boss", "Intro"])
    }
}
