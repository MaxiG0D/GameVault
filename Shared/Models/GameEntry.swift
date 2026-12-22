import Foundation
import SwiftData

@Model
final class GameEntry {
    var id: UUID = UUID()
    var igdbId: Int?
    var title: String = ""
    var platform: String = ""
    var statusRaw: String = GameStatus.queued.rawValue
    var releaseYear: Int?
    var releaseDate: Date?
    var developer: String = ""
    var genres: String = ""
    var summary: String = ""
    var coverURLString: String?

    var ttbHastilySeconds: Int?
    var ttbNormallySeconds: Int?
    var ttbCompletelySeconds: Int?
    var ttbCustomSeconds: Int?
    var preferredTTBModeRaw: String = TimeToBeatMode.normally.rawValue

    var manualPlaytimeAdjustmentSeconds: Int = 0
    var rating: Int?
    var reviewText: String = ""
    var reviewUpdatedAt: Date?

    var queueOrder: Int = 0
    var startedAt: Date?
    var finishedAt: Date?
    var lastPlayedAt: Date?
    var addedAt: Date = Date.now
    var updatedAt: Date = Date.now

    @Relationship(deleteRule: .cascade, inverse: \PlaySession.game)
    var sessions: [PlaySession]? = []

    init(
        id: UUID = UUID(),
        igdbId: Int? = nil,
        title: String = "",
        platform: String = "",
        status: GameStatus = .queued,
        releaseYear: Int? = nil,
        releaseDate: Date? = nil,
        developer: String = "",
        genres: String = "",
        summary: String = "",
        coverURLString: String? = nil,
        ttbHastilySeconds: Int? = nil,
        ttbNormallySeconds: Int? = nil,
        ttbCompletelySeconds: Int? = nil,
        ttbCustomSeconds: Int? = nil,
        preferredTTBMode: TimeToBeatMode = .normally,
        manualPlaytimeAdjustmentSeconds: Int = 0,
        rating: Int? = nil,
        reviewText: String = "",
        reviewUpdatedAt: Date? = nil,
        queueOrder: Int = 0,
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        lastPlayedAt: Date? = nil,
        addedAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.igdbId = igdbId
        self.title = title
        self.platform = platform
        self.statusRaw = status.rawValue
        self.releaseYear = releaseYear
        self.releaseDate = releaseDate
        self.developer = developer
        self.genres = genres
        self.summary = summary
        self.coverURLString = coverURLString
        self.ttbHastilySeconds = ttbHastilySeconds
        self.ttbNormallySeconds = ttbNormallySeconds
        self.ttbCompletelySeconds = ttbCompletelySeconds
        self.ttbCustomSeconds = ttbCustomSeconds
        self.preferredTTBModeRaw = preferredTTBMode.rawValue
        self.manualPlaytimeAdjustmentSeconds = manualPlaytimeAdjustmentSeconds
        self.rating = rating.map { min(10, max(1, $0)) }
        self.reviewText = reviewText
        self.reviewUpdatedAt = reviewUpdatedAt
        self.queueOrder = queueOrder
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.lastPlayedAt = lastPlayedAt
        self.addedAt = addedAt
        self.updatedAt = updatedAt
        self.sessions = []
    }

    var status: GameStatus {
        get { GameStatus(rawValue: statusRaw) ?? .queued }
        set { statusRaw = newValue.rawValue }
    }

    var preferredTTBMode: TimeToBeatMode {
        get { TimeToBeatMode(rawValue: preferredTTBModeRaw) ?? .normally }
        set { preferredTTBModeRaw = newValue.rawValue }
    }

    var sortedSessions: [PlaySession] {
        (sessions ?? []).sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.createdAt > rhs.createdAt
        }
    }

    var sessionPlaytimeSeconds: Int {
        (sessions ?? []).reduce(0) { $0 + max(0, $1.durationSeconds) }
    }

    var totalPlaytimeSeconds: Int {
        max(0, manualPlaytimeAdjustmentSeconds + sessionPlaytimeSeconds)
    }

    var totalPlaytimeHours: Double {
        Double(totalPlaytimeSeconds) / 3600.0
    }

    var ttbSecondsForPreferredMode: Int? {
        switch preferredTTBMode {
        case .hastily: ttbHastilySeconds ?? ttbNormallySeconds ?? ttbCompletelySeconds
        case .normally: ttbNormallySeconds ?? ttbHastilySeconds ?? ttbCompletelySeconds
        case .completely: ttbCompletelySeconds ?? ttbNormallySeconds ?? ttbHastilySeconds
        }
    }

    var effectiveTTBSeconds: Int? {
        if let custom = ttbCustomSeconds, custom > 0 {
            return custom
        }
        if let modeValue = ttbSecondsForPreferredMode, modeValue > 0 {
            return modeValue
        }
        return nil
    }

    var effectiveTTBHours: Double? {
        guard let seconds = effectiveTTBSeconds, seconds > 0 else { return nil }
        return Double(seconds) / 3600.0
    }

    var progressFraction: Double? {
        guard let ttb = effectiveTTBSeconds, ttb > 0 else { return nil }
        return min(1.0, max(0.0, Double(totalPlaytimeSeconds) / Double(ttb)))
    }

    var isUnreleased: Bool {
        guard let releaseDate else { return false }
        return releaseDate > .now
    }

    func daysUntilRelease(from now: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let releaseDate else { return nil }
        let startToday = calendar.startOfDay(for: now)
        let startRelease = calendar.startOfDay(for: releaseDate)
        guard startRelease > startToday else { return nil }
        return calendar.dateComponents([.day], from: startToday, to: startRelease).day
    }

    var releaseCountdownLabel: String? {
        guard let days = daysUntilRelease() else { return nil }
        return DurationFormatter.releaseCountdown(days: days)
    }

    var heroSortDate: Date {
        lastPlayedAt ?? startedAt ?? updatedAt
    }

    var byline: String {
        var parts: [String] = []
        if !developer.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(developer)
        }
        if let releaseYear {
            parts.append(String(releaseYear))
        }
        return parts.joined(separator: " · ")
    }

    func ttbSeconds(for mode: TimeToBeatMode) -> Int? {
        switch mode {
        case .hastily: ttbHastilySeconds
        case .normally: ttbNormallySeconds
        case .completely: ttbCompletelySeconds
        }
    }

    func activityDate(inYear year: Int, calendar: Calendar = .current) -> Date? {
        if let finishedAt, calendar.component(.year, from: finishedAt) == year {
            return finishedAt
        }
        let latestSessionInYear = (sessions ?? [])
            .map(\.date)
            .filter { calendar.component(.year, from: $0) == year }
            .max()
        if let latestSessionInYear {
            return latestSessionInYear
        }
        if let startedAt, calendar.component(.year, from: startedAt) == year {
            return startedAt
        }
        return nil
    }

    func allActivityYears(calendar: Calendar = .current) -> Set<Int> {
        var years = Set<Int>()
        if let finishedAt {
            years.insert(calendar.component(.year, from: finishedAt))
        }
        if let startedAt {
            years.insert(calendar.component(.year, from: startedAt))
        }
        for session in sessions ?? [] {
            years.insert(calendar.component(.year, from: session.date))
        }
        return years
    }

    func logSession(durationSeconds: Int, date: Date = .now, note: String = "", in context: ModelContext) {
        let clamped = max(60, durationSeconds)
        let session = PlaySession(
            date: date,
            durationSeconds: clamped,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            game: self
        )
        context.insert(session)
        if sessions == nil {
            sessions = []
        }
        sessions?.append(session)

        if startedAt == nil {
            startedAt = date
        } else if let currentStart = startedAt, date < currentStart {
            startedAt = date
        }

        if let currentLast = lastPlayedAt {
            lastPlayedAt = max(currentLast, date)
        } else {
            lastPlayedAt = date
        }
        updatedAt = .now
    }

    func setTotalPlaytime(seconds: Int, now: Date = .now) {
        let target = max(0, seconds)
        manualPlaytimeAdjustmentSeconds = target - sessionPlaytimeSeconds
        if target > 0 {
            if startedAt == nil { startedAt = now }
            lastPlayedAt = now
        }
        updatedAt = now
    }

    func setRating(_ newRating: Int?) {
        guard let newRating else {
            rating = nil
            updatedAt = .now
            return
        }
        rating = min(10, max(1, newRating))
        updatedAt = .now
    }

    func transitionStatus(to newStatus: GameStatus, nextQueueOrder: Int, now: Date = .now) {
        let oldStatus = status
        status = newStatus
        updatedAt = now

        switch newStatus {
        case .playing:
            if startedAt == nil { startedAt = now }
            if oldStatus != .playing { lastPlayedAt = now }
            finishedAt = nil
        case .queued:
            if oldStatus != .queued {
                queueOrder = nextQueueOrder
            }
            finishedAt = nil
        case .onHold:
            finishedAt = nil
        case .completed:
            if startedAt == nil { startedAt = now }
            if finishedAt == nil { finishedAt = now }
            if lastPlayedAt == nil { lastPlayedAt = finishedAt }
        case .dropped:
            if finishedAt == nil { finishedAt = now }
        }
    }
}

extension Sequence where Element == GameEntry {
    /// Every queued game in stored priority order, released or not.
    func queuedByPriority() -> [GameEntry] {
        filter { $0.status == .queued }.sorted { lhs, rhs in
            if lhs.queueOrder != rhs.queueOrder { return lhs.queueOrder < rhs.queueOrder }
            return lhs.addedAt < rhs.addedAt
        }
    }

    /// Queued games that can be played today, in priority order.
    func readyQueue() -> [GameEntry] {
        queuedByPriority().filter { !$0.isUnreleased }
    }

    /// Queued games that aren't out yet, soonest first.
    func comingSoonQueue() -> [GameEntry] {
        queuedByPriority().filter(\.isUnreleased).sorted { lhs, rhs in
            let left = lhs.releaseDate ?? .distantFuture
            let right = rhs.releaseDate ?? .distantFuture
            if left != right { return left < right }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    /// Reorders the released games while every unreleased game keeps its own slot,
    /// so it lands where it was ranked once it comes out.
    func applyReadyQueueOrder(_ orderedIDs: [UUID]) {
        let all = queuedByPriority()
        let ready = all.filter { !$0.isUnreleased }
        let byID = Dictionary(ready.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        var reordered = orderedIDs.compactMap { id in seen.insert(id).inserted ? byID[id] : nil }
        reordered += ready.filter { !seen.contains($0.id) }

        var next = reordered.makeIterator()
        for (index, slot) in all.enumerated() {
            guard let game = slot.isUnreleased ? slot : next.next() else { continue }
            if game.queueOrder != index {
                game.queueOrder = index
                game.updatedAt = .now
            }
        }
    }
}
