import Foundation
import OSLog
import SwiftData

@MainActor
enum SampleDataSeeder {
    private static let logger = Logger(subsystem: "com.maxgariepy.GameVault", category: "SampleData")

    private static let sampleSignatures: Set<String> = [
        "metaphor: refantazio::atlus",
        "hades ii::supergiant games",
        "sekiro: shadows die twice::fromsoftware",
        "hollow knight: silksong::team cherry",
        "clair obscur: expedition 33::sandfall interactive",
        "blue prince::dogubomb",
        "grand theft auto vi::rockstar games",
        "elden ring::fromsoftware",
        "balatro::localthunk",
        "animal well::shared memory",
        "persona 3 reload::atlus",
        "starfield::bethesda"
    ]

    private static let legacyUnfinishedSampleReviews: Set<String> = [
        "Sharp turn-based combat with the Archetype system and almost zero filler pacing. Art direction and sound design are Atlus at their best.",
        "Loved the Archetype job system and brisk pacing — almost zero filler. Atlus art direction and soundtrack at their peak.",
        "Even deeper build variety than the original. Every run feels distinct and effortless to pick up for 30 minutes.",
        "Once the parry rhythm clicks, nothing else feels this crisp.",
        "Paused halfway through Tartarus — coming back after Metaphor.",
        "Too many loading screens and menus; never clicked."
    ]

    static func isSampleSeededGame(_ game: GameEntry) -> Bool {
        guard game.igdbId == nil else { return false }
        let key = "\(game.title.lowercased())::\(game.developer.lowercased())"
        guard sampleSignatures.contains(key) else { return false }

        if game.coverURLString?.contains("shared.fastly.steamstatic.com") == true {
            return true
        }
        if game.title == "Grand Theft Auto VI" && game.platform == "PS5" && game.coverURLString == nil {
            return true
        }
        if game.title == "Starfield"
            && game.platform == "PC"
            && game.coverURLString == nil
            && game.manualPlaytimeAdjustmentSeconds == 14 * 3600 {
            return true
        }
        return false
    }

    @discardableResult
    static func pruneSampleGamesIfRealLibraryPresent(in context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<GameEntry>()
        guard let games = try? context.fetch(descriptor), !games.isEmpty else { return 0 }
        guard games.contains(where: { !isSampleSeededGame($0) }) else { return 0 }

        let samples = games.filter { isSampleSeededGame($0) }
        guard !samples.isEmpty else { return 0 }

        for sample in samples {
            context.delete(sample)
        }
        try? context.save()
        AppConstants.sharedDefaults.set(true, forKey: AppConstants.hasDismissedSampleDataKey)
        SharedModelContainer.reloadWidgets()
        logger.info("Pruned \(samples.count) sample games because real library entries are present")
        return samples.count
    }

    static func seedIfNeeded(in context: ModelContext) {
        pruneSampleGamesIfRealLibraryPresent(in: context)
        let descriptor = FetchDescriptor<GameEntry>()
        let count = (try? context.fetchCount(descriptor)) ?? 0
        if count == 0 {
            let dismissed = AppConstants.sharedDefaults.bool(forKey: AppConstants.hasDismissedSampleDataKey)
            if !SharedModelContainer.hasCloudKitEntitlement && !dismissed {
                seed(in: context)
            }
        } else {
            cleanupLegacySampleReviews(in: context)
        }
    }

    private static func cleanupLegacySampleReviews(in context: ModelContext) {
        let descriptor = FetchDescriptor<GameEntry>()
        guard let games = try? context.fetch(descriptor) else { return }
        var didChange = false
        for game in games where game.status != .completed {
            let trimmed = game.reviewText.trimmingCharacters(in: .whitespacesAndNewlines)
            if legacyUnfinishedSampleReviews.contains(trimmed) {
                game.rating = nil
                game.reviewText = ""
                game.reviewUpdatedAt = nil
                game.updatedAt = .now
                didChange = true
            }
        }
        if didChange {
            try? context.save()
            SharedModelContainer.reloadWidgets()
        }
    }

    static func seed(in context: ModelContext) {
        let calendar = Calendar.current
        let now = Date.now

        func daysAgo(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: -days, to: now) ?? now
        }

        func date(year: Int, month: Int, day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 20)) ?? now
        }

        func steamCover(_ id: Int) -> String {
            "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(id)/library_600x900.jpg"
        }

        let currentYear = calendar.component(.year, from: now)

        // Playing (3 games — Metaphor is Hero by most recent lastPlayedAt)
        let metaphor = GameEntry(
            title: "Metaphor: ReFantazio",
            platform: "PS5",
            status: .playing,
            releaseYear: 2024,
            developer: "Atlus",
            genres: "JRPG",
            summary: "Set in the United Kingdom of Euchronia, enter a royal tournament for the throne in a high-fantasy RPG from the creators of Persona 5.",
            coverURLString: steamCover(2679460),
            ttbHastilySeconds: 54 * 3600,
            ttbNormallySeconds: 65 * 3600,
            ttbCompletelySeconds: 98 * 3600,
            manualPlaytimeAdjustmentSeconds: Int(38.25 * 3600),
            startedAt: daysAgo(39),
            lastPlayedAt: daysAgo(1),
            addedAt: daysAgo(45),
            updatedAt: daysAgo(1)
        )

        let hades2 = GameEntry(
            title: "Hades II",
            platform: "Steam Deck",
            status: .playing,
            releaseYear: 2025,
            developer: "Supergiant Games",
            genres: "Roguelike",
            summary: "Battle beyond the Underworld using dark sorcery as you take on the Titan of Time.",
            coverURLString: steamCover(1145350),
            ttbHastilySeconds: 19 * 3600,
            ttbNormallySeconds: 25 * 3600,
            ttbCompletelySeconds: 62 * 3600,
            manualPlaytimeAdjustmentSeconds: Int(16.0 * 3600),
            startedAt: daysAgo(19),
            lastPlayedAt: daysAgo(3),
            addedAt: daysAgo(24),
            updatedAt: daysAgo(3)
        )

        let sekiro = GameEntry(
            title: "Sekiro: Shadows Die Twice",
            platform: "PS5",
            status: .playing,
            releaseYear: 2019,
            developer: "FromSoftware",
            genres: "Action",
            summary: "Carve your own clever path to vengeance in a tense, blade-clashing reimagining of Sengoku-era Japan.",
            coverURLString: steamCover(814380),
            ttbHastilySeconds: 22 * 3600,
            ttbNormallySeconds: 30 * 3600,
            ttbCompletelySeconds: 68 * 3600,
            manualPlaytimeAdjustmentSeconds: Int(17.5 * 3600),
            startedAt: daysAgo(28),
            lastPlayedAt: daysAgo(5),
            addedAt: daysAgo(32),
            updatedAt: daysAgo(5)
        )

        // Queue (single prioritized list, includes an unreleased game)
        let silksong = GameEntry(
            title: "Hollow Knight: Silksong",
            platform: "Switch 2",
            status: .queued,
            releaseYear: 2025,
            developer: "Team Cherry",
            genres: "Metroidvania",
            coverURLString: steamCover(1030300),
            ttbHastilySeconds: 20 * 3600,
            ttbNormallySeconds: 28 * 3600,
            ttbCompletelySeconds: 45 * 3600,
            queueOrder: 0,
            addedAt: daysAgo(60),
            updatedAt: daysAgo(10)
        )

        let expedition33 = GameEntry(
            title: "Clair Obscur: Expedition 33",
            platform: "PS5",
            status: .queued,
            releaseYear: 2025,
            developer: "Sandfall Interactive",
            genres: "RPG",
            coverURLString: steamCover(1903340),
            ttbHastilySeconds: 28 * 3600,
            ttbNormallySeconds: 35 * 3600,
            ttbCompletelySeconds: 58 * 3600,
            queueOrder: 1,
            addedAt: daysAgo(52),
            updatedAt: daysAgo(12)
        )

        let bluePrince = GameEntry(
            title: "Blue Prince",
            platform: "Mac",
            status: .queued,
            releaseYear: 2025,
            developer: "Dogubomb",
            genres: "Puzzle",
            coverURLString: steamCover(1569580),
            ttbHastilySeconds: 12 * 3600,
            ttbNormallySeconds: 18 * 3600,
            ttbCompletelySeconds: 40 * 3600,
            queueOrder: 2,
            addedAt: daysAgo(40),
            updatedAt: daysAgo(15)
        )

        let upcoming = GameEntry(
            title: "Grand Theft Auto VI",
            platform: "PS5",
            status: .queued,
            releaseYear: currentYear + 1,
            releaseDate: date(year: currentYear + 1, month: 5, day: 26),
            developer: "Rockstar Games",
            genres: "Action Adventure",
            queueOrder: 3,
            addedAt: daysAgo(90),
            updatedAt: daysAgo(20)
        )

        // Completed (Timeline history)
        let eldenRing = GameEntry(
            title: "Elden Ring",
            platform: "PS5",
            status: .completed,
            releaseYear: 2022,
            developer: "FromSoftware",
            genres: "Action RPG",
            coverURLString: steamCover(1245620),
            ttbHastilySeconds: 46 * 3600,
            ttbNormallySeconds: 60 * 3600,
            ttbCompletelySeconds: 132 * 3600,
            manualPlaytimeAdjustmentSeconds: 78 * 3600,
            rating: 10,
            reviewText: "Unmatched sense of scale and discovery. Still the benchmark for open-world level design.",
            reviewUpdatedAt: date(year: currentYear, month: 10, day: 18),
            startedAt: date(year: currentYear, month: 9, day: 1),
            finishedAt: date(year: currentYear, month: 10, day: 18),
            lastPlayedAt: date(year: currentYear, month: 10, day: 18),
            addedAt: date(year: currentYear, month: 8, day: 25),
            updatedAt: date(year: currentYear, month: 10, day: 18)
        )

        let balatro = GameEntry(
            title: "Balatro",
            platform: "Mac",
            status: .completed,
            releaseYear: 2024,
            developer: "LocalThunk",
            genres: "Roguelike",
            coverURLString: steamCover(2379780),
            ttbHastilySeconds: 8 * 3600,
            ttbNormallySeconds: 15 * 3600,
            ttbCompletelySeconds: 110 * 3600,
            manualPlaytimeAdjustmentSeconds: 34 * 3600,
            rating: 9,
            reviewText: "Deceptively simple poker roguelike that took over every spare 20 minutes of my summer.",
            reviewUpdatedAt: date(year: currentYear, month: 8, day: 9),
            startedAt: date(year: currentYear, month: 7, day: 2),
            finishedAt: date(year: currentYear, month: 8, day: 9),
            lastPlayedAt: date(year: currentYear, month: 8, day: 9),
            addedAt: date(year: currentYear, month: 7, day: 1),
            updatedAt: date(year: currentYear, month: 8, day: 9)
        )

        let animalWell = GameEntry(
            title: "Animal Well",
            platform: "Switch",
            status: .completed,
            releaseYear: 2024,
            developer: "Shared Memory",
            genres: "Metroidvania",
            coverURLString: steamCover(813230),
            ttbHastilySeconds: 6 * 3600,
            ttbNormallySeconds: 9 * 3600,
            ttbCompletelySeconds: 22 * 3600,
            manualPlaytimeAdjustmentSeconds: 11 * 3600,
            rating: 9,
            reviewText: "Pure atmosphere and curiosity without a single tutorial popup.",
            reviewUpdatedAt: date(year: currentYear, month: 6, day: 4),
            startedAt: date(year: currentYear, month: 5, day: 20),
            finishedAt: date(year: currentYear, month: 6, day: 4),
            lastPlayedAt: date(year: currentYear, month: 6, day: 4),
            addedAt: date(year: currentYear, month: 5, day: 18),
            updatedAt: date(year: currentYear, month: 6, day: 4)
        )

        let previousYearGame = GameEntry(
            title: "Persona 3 Reload",
            platform: "PS5",
            status: .onHold,
            releaseYear: 2024,
            developer: "Atlus",
            genres: "JRPG",
            coverURLString: steamCover(2161700),
            ttbHastilySeconds: 52 * 3600,
            ttbNormallySeconds: 65 * 3600,
            ttbCompletelySeconds: 100 * 3600,
            manualPlaytimeAdjustmentSeconds: 31 * 3600,
            startedAt: date(year: currentYear - 1, month: 10, day: 3),
            lastPlayedAt: date(year: currentYear - 1, month: 11, day: 12),
            addedAt: date(year: currentYear - 1, month: 10, day: 1),
            updatedAt: date(year: currentYear - 1, month: 11, day: 12)
        )

        let starfield = GameEntry(
            title: "Starfield",
            platform: "PC",
            status: .dropped,
            releaseYear: 2023,
            developer: "Bethesda",
            genres: "RPG",
            ttbHastilySeconds: 22 * 3600,
            ttbNormallySeconds: 38 * 3600,
            ttbCompletelySeconds: 115 * 3600,
            manualPlaytimeAdjustmentSeconds: 14 * 3600,
            startedAt: date(year: currentYear - 1, month: 3, day: 10),
            finishedAt: date(year: currentYear - 1, month: 4, day: 8),
            lastPlayedAt: date(year: currentYear - 1, month: 4, day: 8),
            addedAt: date(year: currentYear - 1, month: 3, day: 10),
            updatedAt: date(year: currentYear - 1, month: 4, day: 8)
        )

        let allGames = [
            metaphor, hades2, sekiro,
            silksong, expedition33, bluePrince, upcoming,
            eldenRing, balatro, animalWell,
            previousYearGame, starfield
        ]
        allGames.forEach { context.insert($0) }

        // Recent play sessions
        metaphor.logSession(durationSeconds: Int(2.5 * 3600), date: daysAgo(1), note: "Brilehaven dungeon", in: context)
        metaphor.logSession(durationSeconds: Int(1.75 * 3600), date: daysAgo(4), note: "Side quests & bonds", in: context)
        hades2.logSession(durationSeconds: 2 * 3600, date: daysAgo(3), note: "Surface run clears", in: context)
        sekiro.logSession(durationSeconds: Int(1.5 * 3600), date: daysAgo(5), note: "Ashina Castle rooftops", in: context)

        try? context.save()
        CoverImageCache.shared.prefetch(urlStrings: allGames.map(\.coverURLString))
        SharedModelContainer.reloadWidgets()
    }

    static func clearAllGames(in context: ModelContext) {
        let descriptor = FetchDescriptor<GameEntry>()
        if let all = try? context.fetch(descriptor) {
            for game in all {
                context.delete(game)
            }
            AppConstants.sharedDefaults.set(true, forKey: AppConstants.hasDismissedSampleDataKey)
            try? context.save()
            SharedModelContainer.reloadWidgets()
        }
    }
}
