import Foundation
import OSLog
import SwiftData

enum GameTrackImportError: LocalizedError, Sendable {
    case unreadableFile
    case missingGamesCSV
    case noGamesFound

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            "Could not read the selected GameTrack export."
        case .missingGamesCSV:
            "This export does not contain a games.csv file."
        case .noGamesFound:
            "No valid games were found in this export."
        }
    }
}

struct ImportedSessionRecord: Sendable, Equatable {
    let date: Date
    let durationSeconds: Int
    let note: String
}

struct ImportedGameRecord: Identifiable, Sendable {
    let id: String
    let igdbId: Int?
    let title: String
    let platform: String
    let status: GameStatus
    let isSteamSyncedCollection: Bool
    let releaseYear: Int?
    let releaseDate: Date?
    let developer: String
    let genres: String
    let summary: String
    let coverURLString: String?
    let ttbHastilySeconds: Int?
    let ttbNormallySeconds: Int?
    let ttbCompletelySeconds: Int?
    let totalPlaytimeSeconds: Int
    let manualPlaytimeAdjustmentSeconds: Int
    let rating: Int?
    let reviewText: String
    let reviewUpdatedAt: Date?
    let queueOrder: Int
    let startedAt: Date?
    let finishedAt: Date?
    let lastPlayedAt: Date?
    let addedAt: Date
    let sessions: [ImportedSessionRecord]
}

struct GameTrackImportPreview: Sendable {
    let sourceName: String
    let exportDate: Date?
    let appVersion: String?
    let games: [ImportedGameRecord]

    var totalCount: Int { games.count }

    var steamSyncedCollectionCount: Int {
        games.filter(\.isSteamSyncedCollection).count
    }

    func filteredGames(includeSteamCollection: Bool) -> [ImportedGameRecord] {
        includeSteamCollection ? games : games.filter { !$0.isSteamSyncedCollection }
    }

    func count(for status: GameStatus, includeSteamCollection: Bool) -> Int {
        filteredGames(includeSteamCollection: includeSteamCollection).filter { $0.status == status }.count
    }

    func reviewCount(includeSteamCollection: Bool) -> Int {
        filteredGames(includeSteamCollection: includeSteamCollection)
            .filter { !$0.reviewText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count
    }

    func sessionCount(includeSteamCollection: Bool) -> Int {
        filteredGames(includeSteamCollection: includeSteamCollection)
            .reduce(0) { $0 + $1.sessions.count }
    }
}

struct GameTrackImportOptions: Sendable {
    var includeSteamCollection: Bool = false
    var replaceExistingLibrary: Bool = false
}

struct GameTrackImportResult: Sendable, Equatable {
    let importedCount: Int
    let skippedCount: Int
    let sessionsImportedCount: Int
}

enum GameTrackImporter {
    private static let logger = Logger(subsystem: "com.maxgariepy.GameVault", category: "Import")
    private static let validYearRange = 1970...2100
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    private static let supportedBasenames: Set<String> = [
        "games.csv",
        "diary.csv",
        "playthroughs.csv",
        "steam_games.csv",
        "manifest.json"
    ]

    static func parsePreview(from url: URL) throws -> GameTrackImportPreview {
        let didStart = url.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let files = try loadSourceFiles(from: url)
        return try parsePreview(files: files, sourceName: url.lastPathComponent)
    }

    static func parsePreview(files: [String: String], sourceName: String) throws -> GameTrackImportPreview {
        let normalizedFiles = Dictionary(uniqueKeysWithValues: files.map { ($0.key.lowercased(), $0.value) })
        guard let gamesCSV = normalizedFiles["games.csv"] else {
            throw GameTrackImportError.missingGamesCSV
        }

        let gameRows = CSVParser.parseRecords(gamesCSV)
        let diaryRows = normalizedFiles["diary.csv"].map(CSVParser.parseRecords) ?? []
        let playthroughRows = normalizedFiles["playthroughs.csv"].map(CSVParser.parseRecords) ?? []
        let steamRows = normalizedFiles["steam_games.csv"].map(CSVParser.parseRecords) ?? []

        let (exportDate, appVersion) = parseManifest(normalizedFiles["manifest.json"])

        let steamGameUUIDs = Set(
            steamRows.compactMap { row -> String? in
                let uuid = (row["game_uuid"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return uuid.isEmpty ? nil : uuid.uppercased()
            }
        )

        var sessionsByGame: [String: [ImportedSessionRecord]] = [:]
        var latestReviewDateByGame: [String: Date] = [:]
        for row in diaryRows {
            let gameUUID = (row["game_uuid"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !gameUUID.isEmpty else { continue }
            let kind = (row["kind"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let date = parseISODate(row["date"])

            if kind == "session" {
                let hours = Double(row["hours_played"] ?? "") ?? 0
                let seconds = Int((hours * 3600).rounded())
                guard seconds > 0 else { continue }
                let note = (row["note"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                sessionsByGame[gameUUID, default: []].append(
                    ImportedSessionRecord(date: date ?? .now, durationSeconds: seconds, note: note)
                )
            } else if kind == "review", let date {
                if let existing = latestReviewDateByGame[gameUUID] {
                    latestReviewDateByGame[gameUUID] = max(existing, date)
                } else {
                    latestReviewDateByGame[gameUUID] = date
                }
            }
        }

        var latestPlaythroughDateByGame: [String: Date] = [:]
        for row in playthroughRows {
            let gameUUID = (row["game_uuid"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !gameUUID.isEmpty else { continue }
            guard let date = parseISODate(row["last_played_at"]) ?? parseISODate(row["date_finished"]) ?? parseISODate(row["date_started"]) else {
                continue
            }
            if let existing = latestPlaythroughDateByGame[gameUUID] {
                latestPlaythroughDateByGame[gameUUID] = max(existing, date)
            } else {
                latestPlaythroughDateByGame[gameUUID] = date
            }
        }

        struct DraftGame {
            let record: ImportedGameRecord
            let stateCode: String
            let priority: Int
        }

        var drafts: [DraftGame] = []
        drafts.reserveCapacity(gameRows.count)

        for row in gameRows {
            let title = (row["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            let rawUUID = (row["uuid"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let uuid = rawUUID.isEmpty ? UUID().uuidString : rawUUID

            let igdbId = parsePositiveInt(row["igdb_id"])
            let developer = firstNonEmpty(row["developer"], row["publisher"])
            let summary = (row["summary"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let coverURL = normalizeIGDBCoverURL(row["poster_url"])
            let platform = resolvePlatform(owned: row["owned_platform"], allPlatforms: row["platforms"])
            let genres = normalizeGenres(row["genres"])

            let releaseDate = sanitizeDate(parseISODate(row["release_date"]))
            let rawYear = sanitizeYear(parsePositiveInt(row["release_year"]))
            let releaseYear = rawYear ?? releaseDate.map { utcCalendar.component(.year, from: $0) }

            let stateCode = (row["game_state"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let status = mapStatus(stateCode: stateCode, legacyStatus: row["status"])

            let ttbHastily = parsePositiveHoursToSeconds(row["time_to_beat_story"])
            let ttbNormally = parsePositiveHoursToSeconds(row["time_to_beat_extras"])
            let ttbCompletely = parsePositiveHoursToSeconds(row["time_to_beat_complete"])

            let ratingValue = parsePositiveInt(row["user_rating"]) ?? parsePositiveInt(row["user_rating_value"])
            let rating = ratingValue.map { min(10, max(1, $0)) }

            let reviewText = firstNonEmpty(row["review"], row["notes"])
            let startedAt = sanitizeDate(parseISODate(row["start_date"]))
            let finishedAt = sanitizeDate(parseISODate(row["finish_date"]))
            let addedAt = sanitizeDate(parseISODate(row["added_date"])) ?? .now
            let reviewUpdatedAt = reviewText.isEmpty ? nil : (sanitizeDate(latestReviewDateByGame[uuid]) ?? finishedAt)

            let baseHours = Double(row["hours_played"] ?? "") ?? 0
            let extraHours = Double(row["additional_playtime"] ?? "") ?? 0
            let totalSeconds = max(0, Int(((baseHours + extraHours) * 3600).rounded()))

            let sessions = (sessionsByGame[uuid] ?? []).sorted { $0.date > $1.date }
            let sessionSeconds = sessions.reduce(0) { $0 + $1.durationSeconds }
            let adjustmentSeconds = max(0, totalSeconds - sessionSeconds)

            let lastPlayedAt = [
                latestPlaythroughDateByGame[uuid],
                sessions.first?.date,
                finishedAt,
                startedAt
            ].compactMap { $0 }.max()

            let isSteamCollection = stateCode == "3"
                && steamGameUUIDs.contains(uuid)
                && totalSeconds == 0
                && reviewText.isEmpty
                && rating == nil
                && sessions.isEmpty

            let rawPriority = Int((row["priority"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1

            let record = ImportedGameRecord(
                id: uuid,
                igdbId: igdbId,
                title: title,
                platform: platform,
                status: status,
                isSteamSyncedCollection: isSteamCollection,
                releaseYear: releaseYear,
                releaseDate: releaseDate,
                developer: developer,
                genres: genres,
                summary: summary,
                coverURLString: coverURL,
                ttbHastilySeconds: ttbHastily,
                ttbNormallySeconds: ttbNormally,
                ttbCompletelySeconds: ttbCompletely,
                totalPlaytimeSeconds: totalSeconds,
                manualPlaytimeAdjustmentSeconds: adjustmentSeconds,
                rating: rating,
                reviewText: reviewText,
                reviewUpdatedAt: reviewUpdatedAt,
                queueOrder: 0,
                startedAt: startedAt,
                finishedAt: finishedAt,
                lastPlayedAt: lastPlayedAt,
                addedAt: addedAt,
                sessions: sessions
            )
            drafts.append(DraftGame(record: record, stateCode: stateCode, priority: rawPriority))
        }

        guard !drafts.isEmpty else {
            throw GameTrackImportError.noGamesFound
        }

        // Assign deterministic queue ordering: curated state 2 first, then non-Steam state 3, then Steam collection.
        let queuedDrafts = drafts
            .filter { $0.record.status == .queued }
            .sorted { lhs, rhs in
                let lhsRank = queueBucketRank(lhs.stateCode, isSteam: lhs.record.isSteamSyncedCollection)
                let rhsRank = queueBucketRank(rhs.stateCode, isSteam: rhs.record.isSteamSyncedCollection)
                if lhsRank != rhsRank { return lhsRank < rhsRank }

                let lhsHasPrio = lhs.priority >= 0
                let rhsHasPrio = rhs.priority >= 0
                if lhsHasPrio != rhsHasPrio { return lhsHasPrio }
                if lhsHasPrio && lhs.priority != rhs.priority { return lhs.priority < rhs.priority }

                if lhsRank == 0 && lhs.record.addedAt != rhs.record.addedAt {
                    return lhs.record.addedAt > rhs.record.addedAt
                }
                return lhs.record.title.localizedCaseInsensitiveCompare(rhs.record.title) == .orderedAscending
            }

        var queueOrderByID: [String: Int] = [:]
        for (index, draft) in queuedDrafts.enumerated() {
            queueOrderByID[draft.record.id] = index
        }

        let orderedGames = drafts.map { draft -> ImportedGameRecord in
            let r = draft.record
            return ImportedGameRecord(
                id: r.id,
                igdbId: r.igdbId,
                title: r.title,
                platform: r.platform,
                status: r.status,
                isSteamSyncedCollection: r.isSteamSyncedCollection,
                releaseYear: r.releaseYear,
                releaseDate: r.releaseDate,
                developer: r.developer,
                genres: r.genres,
                summary: r.summary,
                coverURLString: r.coverURLString,
                ttbHastilySeconds: r.ttbHastilySeconds,
                ttbNormallySeconds: r.ttbNormallySeconds,
                ttbCompletelySeconds: r.ttbCompletelySeconds,
                totalPlaytimeSeconds: r.totalPlaytimeSeconds,
                manualPlaytimeAdjustmentSeconds: r.manualPlaytimeAdjustmentSeconds,
                rating: r.rating,
                reviewText: r.reviewText,
                reviewUpdatedAt: r.reviewUpdatedAt,
                queueOrder: queueOrderByID[r.id] ?? 0,
                startedAt: r.startedAt,
                finishedAt: r.finishedAt,
                lastPlayedAt: r.lastPlayedAt,
                addedAt: r.addedAt,
                sessions: r.sessions
            )
        }

        return GameTrackImportPreview(
            sourceName: sourceName,
            exportDate: exportDate,
            appVersion: appVersion,
            games: orderedGames
        )
    }

    @MainActor
    static func commit(
        preview: GameTrackImportPreview,
        options: GameTrackImportOptions,
        into context: ModelContext
    ) throws -> GameTrackImportResult {
        let toImport = preview.filteredGames(includeSteamCollection: options.includeSteamCollection)

        if options.replaceExistingLibrary {
            let existing = (try? context.fetch(FetchDescriptor<GameEntry>())) ?? []
            for game in existing {
                context.delete(game)
            }
            try context.save()
        }

        var existingIGDBIDs = Set<Int>()
        var existingTitlePlatformKeys = Set<String>()
        var nextQueueOrder = 0

        if !options.replaceExistingLibrary {
            let existing = (try? context.fetch(FetchDescriptor<GameEntry>())) ?? []
            for game in existing {
                if let igdbId = game.igdbId {
                    existingIGDBIDs.insert(igdbId)
                }
                existingTitlePlatformKeys.insert(dedupeKey(title: game.title, platform: game.platform))
                if game.status == .queued {
                    nextQueueOrder = max(nextQueueOrder, game.queueOrder + 1)
                }
            }
        }

        var importedCount = 0
        var skippedCount = 0
        var sessionsImportedCount = 0
        var insertedEntries: [GameEntry] = []

        for record in toImport.sorted(by: { $0.queueOrder < $1.queueOrder }) {
            let key = dedupeKey(title: record.title, platform: record.platform)
            if !options.replaceExistingLibrary {
                if let igdbId = record.igdbId, existingIGDBIDs.contains(igdbId) {
                    skippedCount += 1
                    continue
                }
                if existingTitlePlatformKeys.contains(key) {
                    skippedCount += 1
                    continue
                }
            }

            let entry = GameEntry(
                igdbId: record.igdbId,
                title: record.title,
                platform: record.platform,
                status: record.status,
                releaseYear: record.releaseYear,
                releaseDate: record.releaseDate,
                developer: record.developer,
                genres: record.genres,
                summary: record.summary,
                coverURLString: record.coverURLString,
                ttbHastilySeconds: record.ttbHastilySeconds,
                ttbNormallySeconds: record.ttbNormallySeconds,
                ttbCompletelySeconds: record.ttbCompletelySeconds,
                preferredTTBMode: .normally,
                manualPlaytimeAdjustmentSeconds: record.manualPlaytimeAdjustmentSeconds,
                rating: record.rating,
                reviewText: record.reviewText,
                reviewUpdatedAt: record.reviewUpdatedAt,
                queueOrder: record.status == .queued ? nextQueueOrder : 0,
                startedAt: record.startedAt,
                finishedAt: record.finishedAt,
                lastPlayedAt: record.lastPlayedAt,
                addedAt: record.addedAt,
                updatedAt: record.lastPlayedAt ?? record.finishedAt ?? record.addedAt
            )
            if record.status == .queued {
                nextQueueOrder += 1
            }

            context.insert(entry)
            for sessionRecord in record.sessions {
                let session = PlaySession(
                    date: sessionRecord.date,
                    durationSeconds: sessionRecord.durationSeconds,
                    note: sessionRecord.note,
                    game: entry
                )
                context.insert(session)
                if entry.sessions == nil {
                    entry.sessions = []
                }
                entry.sessions?.append(session)
                sessionsImportedCount += 1
            }

            if let igdbId = record.igdbId {
                existingIGDBIDs.insert(igdbId)
            }
            existingTitlePlatformKeys.insert(key)
            insertedEntries.append(entry)
            importedCount += 1
        }

        try context.save()
        AppConstants.sharedDefaults.set(true, forKey: AppConstants.hasDismissedSampleDataKey)

        // Prefetch posters in priority order so Playing, Queue, Timeline, and Widgets warm cleanly.
        let playingEntries = insertedEntries
            .filter { $0.status == .playing }
            .sorted { $0.heroSortDate > $1.heroSortDate }
        let queuedEntries = Array(
            insertedEntries
                .filter { $0.status == .queued }
                .sorted { $0.queueOrder < $1.queueOrder }
                .prefix(24)
        )
        let completedEntries = Array(
            insertedEntries
                .filter { $0.status == .completed }
                .sorted { ($0.finishedAt ?? .distantPast) > ($1.finishedAt ?? .distantPast) }
                .prefix(24)
        )
        var prioritizedIDs = Set<UUID>()
        var prioritizedURLs: [String?] = []
        for entry in playingEntries + queuedEntries + completedEntries + insertedEntries {
            if prioritizedIDs.insert(entry.id).inserted {
                prioritizedURLs.append(entry.coverURLString)
            }
        }

        CoverImageCache.shared.prefetch(urlStrings: prioritizedURLs)
        SharedModelContainer.reloadWidgets()

        let storeGames = (try? context.fetch(FetchDescriptor<GameEntry>())) ?? []
        let playingCount = storeGames.filter { $0.status == .playing }.count
        let queuedCount = storeGames.filter { $0.status == .queued }.count
        let onHoldCount = storeGames.filter { $0.status == .onHold }.count
        let completedCount = storeGames.filter { $0.status == .completed }.count
        let droppedCount = storeGames.filter { $0.status == .dropped }.count
        logger.info("GameTrack import complete: imported=\(importedCount) skipped=\(skippedCount) sessions=\(sessionsImportedCount) totalInStore=\(storeGames.count) playing=\(playingCount) queued=\(queuedCount) onHold=\(onHoldCount) completed=\(completedCount) dropped=\(droppedCount)")

        return GameTrackImportResult(
            importedCount: importedCount,
            skippedCount: skippedCount,
            sessionsImportedCount: sessionsImportedCount
        )
    }

    // MARK: - Helpers

    private static func loadSourceFiles(from url: URL) throws -> [String: String] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw GameTrackImportError.unreadableFile
        }

        if isDirectory.boolValue {
            var collected: [String: String] = [:]
            let fm = FileManager.default
            guard let topItems = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
                throw GameTrackImportError.unreadableFile
            }
            var candidates = topItems
            for item in topItems {
                if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                   let nested = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    candidates.append(contentsOf: nested)
                }
            }
            for fileURL in candidates {
                let name = fileURL.lastPathComponent.lowercased()
                if supportedBasenames.contains(name),
                   let data = try? Data(contentsOf: fileURL) {
                    collected[name] = String(decoding: data, as: UTF8.self)
                }
            }
            return collected
        }

        let ext = url.pathExtension.lowercased()
        if ext == "zip" {
            guard let data = try? Data(contentsOf: url) else {
                throw GameTrackImportError.unreadableFile
            }
            return try ZipArchiveReader.extractUTF8TextFiles(from: data, matchingBasenames: supportedBasenames)
        }

        if ext == "csv" {
            guard let data = try? Data(contentsOf: url) else {
                throw GameTrackImportError.unreadableFile
            }
            var collected: [String: String] = ["games.csv": String(decoding: data, as: UTF8.self)]
            let parent = url.deletingLastPathComponent()
            for sibling in supportedBasenames where sibling != "games.csv" {
                let siblingURL = parent.appendingPathComponent(sibling)
                if let siblingData = try? Data(contentsOf: siblingURL) {
                    collected[sibling] = String(decoding: siblingData, as: UTF8.self)
                }
            }
            return collected
        }

        throw GameTrackImportError.unreadableFile
    }

    private static func parseManifest(_ jsonText: String?) -> (Date?, String?) {
        guard let jsonText, let data = jsonText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, nil)
        }
        let date = parseISODate(object["exportDate"] as? String)
        let version = object["appVersion"] as? String
        return (date, version)
    }

    static func mapStatus(stateCode: String, legacyStatus: String?) -> GameStatus {
        switch stateCode {
        case "1": return .playing
        case "2": return .queued
        case "3": return .queued
        case "4": return .completed
        case "5": return .dropped
        default: break
        }

        let normalized = (legacyStatus ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.contains("playing") { return .playing }
        if normalized.contains("hold") || normalized.contains("shelv") { return .onHold }
        if normalized.contains("complet") || normalized.contains("finish") { return .completed }
        if normalized.contains("drop") || normalized.contains("abandon") { return .dropped }
        return .queued
    }

    static func sanitizeYear(_ year: Int?) -> Int? {
        guard let year, validYearRange.contains(year) else { return nil }
        return year
    }

    static func sanitizeDate(_ date: Date?) -> Date? {
        guard let date else { return nil }
        let year = utcCalendar.component(.year, from: date)
        guard validYearRange.contains(year) else { return nil }
        return date
    }

    static func normalizeIGDBCoverURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let marker = "images.igdb.com/igdb/image/upload/"
        if let range = trimmed.range(of: marker) {
            let tail = String(trimmed[range.upperBound...])
            let parts = tail.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: true)
            if parts.count >= 2, parts[0].hasPrefix("t_") {
                let filePart = String(parts[1])
                let imageID = (filePart as NSString).deletingPathExtension
                if !imageID.isEmpty {
                    return "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/\(imageID).jpg"
                }
            }
        }
        return trimmed
    }

    static func normalizeGenres(_ raw: String?) -> String {
        guard let raw else { return "" }
        let cleaned = raw
            .split(separator: "|")
            .compactMap { part -> String? in
                var slice = Substring(part.trimmingCharacters(in: .whitespacesAndNewlines))
                while let first = slice.first, !first.isLetter && !first.isNumber {
                    slice = slice.dropFirst()
                }
                let result = slice.trimmingCharacters(in: .whitespacesAndNewlines)
                return result.isEmpty ? nil : result
            }
        return cleaned.joined(separator: ", ")
    }

    private static func resolvePlatform(owned: String?, allPlatforms: String?) -> String {
        let ownedTrimmed = (owned ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !ownedTrimmed.isEmpty { return ownedTrimmed }

        let parts = (allPlatforms ?? "")
            .split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.first ?? ""
    }

    private static func queueBucketRank(_ stateCode: String, isSteam: Bool) -> Int {
        if stateCode == "2" { return 0 }
        if !isSteam { return 1 }
        return 2
    }

    private static func parsePositiveInt(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        guard let value = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else {
            return nil
        }
        return value
    }

    private static func parsePositiveHoursToSeconds(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        guard let hours = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)), hours > 0 else {
            return nil
        }
        return Int((hours * 3600).rounded())
    }

    private static func firstNonEmpty(_ first: String?, _ second: String?) -> String {
        let a = (first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.isEmpty { return a }
        return (second ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func dedupeKey(title: String, platform: String) -> String {
        "\(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())::\(platform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    private static func parseISODate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: trimmed) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: trimmed)
    }
}
