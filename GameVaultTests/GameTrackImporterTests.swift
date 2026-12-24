import Compression
import Foundation
import SwiftData
import Testing
@testable import GameVault

@MainActor
struct GameTrackImporterTests {
    @Test func csvParserHandlesMultilineQuotesAndBOM() {
        let raw = "\u{FEFF}title,review,rating\r\n\"007, First Light\",\"Great \"\"spy\"\" game.\nLoved the ending.\",8\r\nBalatro,,9\r\n"
        let records = CSVParser.parseRecords(raw)

        #expect(records.count == 2)
        #expect(records[0]["title"] == "007, First Light")
        #expect(records[0]["review"] == "Great \"spy\" game.\nLoved the ending.")
        #expect(records[0]["rating"] == "8")
        #expect(records[1]["title"] == "Balatro")
        #expect(records[1]["review"] == "")
        #expect(records[1]["rating"] == "9")

        let encoded = CSVParser.encode(
            headers: ["title", "review"],
            rows: [["007, First Light", "Line 1\n\"Line 2\""]]
        )
        let roundTripped = CSVParser.parseRecords(encoded)
        #expect(roundTripped.count == 1)
        #expect(roundTripped[0]["title"] == "007, First Light")
        #expect(roundTripped[0]["review"] == "Line 1\n\"Line 2\"")
    }

    @Test func zipArchiveReaderExtractsStoredAndDeflatedEntries() throws {
        let sampleA = Data("alpha,beta\n1,2\n".utf8)
        let sampleB = Data(String(repeating: "GameVault DEFLATE test row!\n", count: 20).utf8)

        let storedZip = makeMinimalZip(entries: [
            (name: "Export/games.csv", content: sampleA, method: 0),
            (name: "__MACOSX/._games.csv", content: Data("junk".utf8), method: 0)
        ])
        let storedResult = try ZipArchiveReader.extractFiles(from: storedZip, matchingBasenames: ["games.csv"])
        #expect(storedResult.count == 1)
        #expect(storedResult["games.csv"] == sampleA)

        let deflatedZip = makeMinimalZip(entries: [
            (name: "Export/diary.csv", content: sampleB, method: 8)
        ])
        let deflatedResult = try ZipArchiveReader.extractFiles(from: deflatedZip, matchingBasenames: ["diary.csv"])
        #expect(deflatedResult.count == 1)
        #expect(deflatedResult["diary.csv"] == sampleB)
    }

    @Test func gameTrackImporterMapsStatusesSessionsAndSteamFiltering() throws {
        let gamesCSV = """
        uuid,igdb_id,title,summary,developer,publisher,poster_url,release_date,release_year,platforms,owned_platform,status,game_state,completion_state,priority,user_rating,user_rating_value,hours_played,additional_playtime,start_date,finish_date,added_date,notes,review,time_to_beat_story,time_to_beat_extras,time_to_beat_complete,genres
        U-PLAY,100,Big Walk,Walk together.,House House,Panic,https://images.igdb.com/igdb/image/upload/t_original/co7h9m.png,2026-08-04T04:00:00.000Z,0,PC|PS5,PC,,1,0,-1,0,0,5.0,0.0,2026-10-08T03:21:50.947Z,,2026-10-01T00:00:00.000Z,,,10.0,14.0,20.0,🌍 Adventure|😎 Indie
        U-QUEUE,200,Cairn,,The Game Bakers,The Game Bakers,https://images.igdb.com/igdb/image/upload/t_original/coabc.png,2027-03-01T00:00:00.000Z,0,PS5,PS5,,2,0,-1,0,0,0.0,0.0,,,2026-11-01T00:00:00.000Z,,,8.0,10.0,15.0,🌍 Adventure
        U-STEAM,300,Untouched Steam Game,,Valve,Valve,,2015-01-01T00:00:00.000Z,0,PC,PC,,3,0,-1,0,0,0.0,0.0,,,2026-01-01T00:00:00.000Z,,,2.0,3.0,4.0,🔫 Shooter
        U-DONE,400,Ocarina of Time,,Nintendo,Nintendo,https://images.igdb.com/igdb/image/upload/t_original/coc7pg.png,2026-11-01T00:00:00.000Z,0,Switch 2,Switch 2,,4,1,-1,10,10,4.0,0.0,2026-11-12T04:48:32.238Z,2026-12-21T04:50:44.310Z,2026-11-10T00:00:00.000Z,,"Perfect game.
        No notes.",17.5,24.0,35.0,⚔️ RPG
        U-DROP,500,Starfield,,Bethesda,Bethesda,,2023-09-06T00:00:00.000Z,0,PC,PC,,5,0,-1,5,5,14.0,0.0,2024-03-10T00:00:00.000Z,2024-04-08T00:00:00.000Z,2024-03-01T00:00:00.000Z,,Meh.,22.0,38.0,115.0,⚔️ RPG
        """

        let diaryCSV = """
        uuid,game_uuid,kind,date,hours_played,note
        D-1,U-PLAY,session,2026-11-12T04:47:26.731Z,1.5,First walk
        D-2,U-DONE,session,2026-12-20T23:45:02.096Z,1.0,Water Temple
        D-3,U-DONE,session,2026-12-21T04:48:33.781Z,1.5,Finale
        D-4,U-DONE,review,2026-12-21T04:50:35.139Z,0.0,Perfect game.
        """

        let playthroughsCSV = """
        uuid,game_uuid,last_played_at,date_finished,date_started
        P-1,U-PLAY,2026-12-19T12:00:00.000Z,,2026-10-08T03:21:50.947Z
        """

        let steamCSV = """
        game_uuid,appid,playtime_forever
        U-STEAM,440,120
        """

        let manifestJSON = """
        {"appVersion":"7.0.3","exportDate":"2026-12-21T11:41:35Z","version":"1.0"}
        """

        let preview = try GameTrackImporter.parsePreview(
            files: [
                "games.csv": gamesCSV,
                "diary.csv": diaryCSV,
                "playthroughs.csv": playthroughsCSV,
                "steam_games.csv": steamCSV,
                "manifest.json": manifestJSON
            ],
            sourceName: "GameTrack_Export.zip"
        )

        #expect(preview.appVersion == "7.0.3")
        #expect(preview.totalCount == 5)
        #expect(preview.steamSyncedCollectionCount == 1)
        #expect(preview.count(for: .playing, includeSteamCollection: false) == 1)
        #expect(preview.count(for: .queued, includeSteamCollection: false) == 1)
        #expect(preview.count(for: .queued, includeSteamCollection: true) == 2)
        #expect(preview.count(for: .completed, includeSteamCollection: false) == 1)
        #expect(preview.count(for: .dropped, includeSteamCollection: false) == 1)
        #expect(preview.reviewCount(includeSteamCollection: false) == 2)
        #expect(preview.sessionCount(includeSteamCollection: false) == 3)

        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        let result = try GameTrackImporter.commit(
            preview: preview,
            options: GameTrackImportOptions(includeSteamCollection: false, replaceExistingLibrary: true),
            into: context
        )
        #expect(result == GameTrackImportResult(importedCount: 4, skippedCount: 0, sessionsImportedCount: 3))

        let fetched = try context.fetch(FetchDescriptor<GameEntry>())
        let bigWalk = try #require(fetched.first { $0.title == "Big Walk" })
        #expect(bigWalk.status == .playing)
        #expect(bigWalk.genres == "Adventure, Indie")
        #expect(bigWalk.coverURLString == "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/co7h9m.jpg")
        #expect(bigWalk.totalPlaytimeSeconds == 5 * 3600)
        #expect(bigWalk.manualPlaytimeAdjustmentSeconds == Int(3.5 * 3600))
        #expect(bigWalk.sessionPlaytimeSeconds == Int(1.5 * 3600))
        #expect(bigWalk.ttbNormallySeconds == 14 * 3600)

        let ocarina = try #require(fetched.first { $0.title == "Ocarina of Time" })
        #expect(ocarina.rating == 10)
        #expect(ocarina.reviewText == "Perfect game.\nNo notes.")
        #expect(ocarina.totalPlaytimeSeconds == 4 * 3600)
        #expect(ocarina.sortedSessions.count == 2)

        // Playthrough last_played_at should win over older session date for Big Walk
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        #expect(bigWalk.lastPlayedAt == formatter.date(from: "2026-12-19T12:00:00.000Z"))

        // Re-importing without replace deduplicates by igdbId/title
        let secondResult = try GameTrackImporter.commit(
            preview: preview,
            options: GameTrackImportOptions(includeSteamCollection: false, replaceExistingLibrary: false),
            into: context
        )
        #expect(secondResult == GameTrackImportResult(importedCount: 0, skippedCount: 4, sessionsImportedCount: 0))
    }

    @Test func libraryExporterProducesValidJSONAndCSV() throws {
        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        let game = GameEntry(
            igdbId: 141114,
            title: "007 First Light",
            platform: "PC",
            status: .completed,
            releaseYear: 2026,
            developer: "IO Interactive",
            genres: "Adventure, Shooter",
            ttbNormallySeconds: 19 * 3600,
            manualPlaytimeAdjustmentSeconds: 12 * 3600,
            rating: 8,
            reviewText: "Fun ride!\nGreat finale."
        )
        context.insert(game)
        game.logSession(durationSeconds: 2 * 3600, note: "Final mission", in: context)

        let jsonData = try LibraryExporter.exportJSONData(games: [game])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(LibraryBackupPayload.self, from: jsonData)
        #expect(decoded.games.count == 1)
        #expect(decoded.games[0].title == "007 First Light")
        #expect(decoded.games[0].totalPlaytimeSeconds == 14 * 3600)
        #expect(decoded.games[0].sessions.count == 1)

        let csvData = LibraryExporter.exportCSVData(games: [game])
        let csvRecords = CSVParser.parseRecords(String(decoding: csvData, as: UTF8.self))
        #expect(csvRecords.count == 1)
        #expect(csvRecords[0]["title"] == "007 First Light")
        #expect(csvRecords[0]["rating"] == "8")
        #expect(csvRecords[0]["review"] == "Fun ride!\nGreat finale.")
    }

    @Test func gameTrackImporterSanitizesSentinelDatesAndUpgradesCoverSizes() throws {
        let gamesCSV = """
        uuid,igdb_id,title,summary,developer,publisher,poster_url,release_date,release_year,platforms,owned_platform,status,game_state,completion_state,priority,user_rating,user_rating_value,hours_played,additional_playtime,start_date,finish_date,added_date,notes,review,time_to_beat_story,time_to_beat_extras,time_to_beat_complete,genres
        U-ENS,1001,Enshrouded,Survival RPG.,Keen Games,Keen Games,https://images.igdb.com/igdb/image/upload/t_cover_big/co123.jpg,4001-01-01T00:00:00.000Z,3000,PC,PC,,5,0,-1,0,0,2.0,0.0,2024-02-01T00:00:00.000Z,2024-02-10T00:00:00.000Z,2024-01-25T00:00:00.000Z,,,20.0,30.0,50.0,⚔️ RPG
        """

        let preview = try GameTrackImporter.parsePreview(
            files: ["games.csv": gamesCSV],
            sourceName: "sentinel_test.zip"
        )
        let record = try #require(preview.games.first)
        #expect(record.releaseDate == nil)
        #expect(record.releaseYear == nil)
        #expect(record.coverURLString == "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/co123.jpg")

        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        _ = try GameTrackImporter.commit(
            preview: preview,
            options: GameTrackImportOptions(includeSteamCollection: false, replaceExistingLibrary: true),
            into: context
        )
        let entry = try #require(try context.fetch(FetchDescriptor<GameEntry>()).first)
        #expect(entry.releaseDate == nil)
        #expect(entry.releaseYear == nil)
        #expect(entry.isUnreleased == false)
    }

    @Test func sampleDataSeederPrunesSampleGamesWithoutTouchingRealLibrary() throws {
        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        SampleDataSeeder.seed(in: context)
        #expect((try context.fetchCount(FetchDescriptor<GameEntry>())) == 12)

        // Add real Elden Ring (with igdbId) and a custom manual game
        let realEldenRing = GameEntry(
            igdbId: 119133,
            title: "Elden Ring",
            platform: "PC",
            status: .completed,
            developer: "FromSoftware",
            coverURLString: "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/co4jni.jpg"
        )
        let manualGame = GameEntry(
            title: "Custom Indie Game",
            platform: "Switch 2",
            status: .queued,
            developer: "Tiny Studio"
        )
        context.insert(realEldenRing)
        context.insert(manualGame)
        try context.save()

        let prunedCount = SampleDataSeeder.pruneSampleGamesIfRealLibraryPresent(in: context)
        #expect(prunedCount == 12)

        let remaining = try context.fetch(FetchDescriptor<GameEntry>())
        #expect(remaining.count == 2)
        #expect(remaining.contains(where: { $0.igdbId == 119133 && $0.title == "Elden Ring" }))
        #expect(remaining.contains(where: { $0.title == "Custom Indie Game" }))
    }

    @Test func realGameTrackExportParsesCleanlyIfPresent() throws {
        guard let exportPath = ProcessInfo.processInfo.environment["GAMETRACK_EXPORT_PATH"],
              !exportPath.isEmpty else {
            return
        }
        let url = URL(fileURLWithPath: exportPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        let preview = try GameTrackImporter.parsePreview(from: url)
        let active = preview.filteredGames(includeSteamCollection: false)

        #expect(active.count == 114)
        #expect(preview.steamSyncedCollectionCount == 218)
        #expect(preview.sessionCount(includeSteamCollection: false) == 25)
        #expect(active.allSatisfy { ($0.releaseYear ?? 0) <= 2100 })
        #expect(active.allSatisfy { $0.coverURLString?.contains("/t_cover_big_2x/") == true })

        let bigWalk = try #require(active.first { $0.title == "Big Walk" })
        #expect(bigWalk.status == .playing)

        let enshrouded = try #require(active.first { $0.title == "Enshrouded" })
        #expect(enshrouded.releaseDate == nil)
        #expect(enshrouded.releaseYear == nil)
    }

    // MARK: - Minimal ZIP Builder for Tests

    private func makeMinimalZip(entries: [(name: String, content: Data, method: UInt16)]) -> Data {
        var output = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let payload: Data
            if entry.method == 8 {
                payload = rawDeflate(entry.content)
            } else {
                payload = entry.content
            }

            let localHeaderOffset = UInt32(output.count)

            // Local File Header
            appendUInt32LE(&output, 0x0403_4b50)
            appendUInt16LE(&output, 20)
            appendUInt16LE(&output, 0)
            appendUInt16LE(&output, entry.method)
            appendUInt16LE(&output, 0)
            appendUInt16LE(&output, 0)
            appendUInt32LE(&output, 0)
            appendUInt32LE(&output, UInt32(payload.count))
            appendUInt32LE(&output, UInt32(entry.content.count))
            appendUInt16LE(&output, UInt16(nameData.count))
            appendUInt16LE(&output, 0)
            output.append(nameData)
            output.append(payload)

            // Central Directory Header
            appendUInt32LE(&centralDirectory, 0x0201_4b50)
            appendUInt16LE(&centralDirectory, 20)
            appendUInt16LE(&centralDirectory, 20)
            appendUInt16LE(&centralDirectory, 0)
            appendUInt16LE(&centralDirectory, entry.method)
            appendUInt16LE(&centralDirectory, 0)
            appendUInt16LE(&centralDirectory, 0)
            appendUInt32LE(&centralDirectory, 0)
            appendUInt32LE(&centralDirectory, UInt32(payload.count))
            appendUInt32LE(&centralDirectory, UInt32(entry.content.count))
            appendUInt16LE(&centralDirectory, UInt16(nameData.count))
            appendUInt16LE(&centralDirectory, 0)
            appendUInt16LE(&centralDirectory, 0)
            appendUInt16LE(&centralDirectory, 0)
            appendUInt16LE(&centralDirectory, 0)
            appendUInt32LE(&centralDirectory, 0)
            appendUInt32LE(&centralDirectory, localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let centralDirOffset = UInt32(output.count)
        output.append(centralDirectory)

        // End of Central Directory
        appendUInt32LE(&output, 0x0605_4b50)
        appendUInt16LE(&output, 0)
        appendUInt16LE(&output, 0)
        appendUInt16LE(&output, UInt16(entries.count))
        appendUInt16LE(&output, UInt16(entries.count))
        appendUInt32LE(&output, UInt32(centralDirectory.count))
        appendUInt32LE(&output, centralDirOffset)
        appendUInt16LE(&output, 0)
        return output
    }

    private func rawDeflate(_ data: Data) -> Data {
        let capacity = max(128, data.count + 64)
        var dest = [UInt8](repeating: 0, count: capacity)
        let encodedCount: Int = data.withUnsafeBytes { rawBuffer in
            guard let src = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return dest.withUnsafeMutableBufferPointer { destBuffer in
                guard let dst = destBuffer.baseAddress else { return 0 }
                return compression_encode_buffer(dst, capacity, src, rawBuffer.count, nil, COMPRESSION_ZLIB)
            }
        }
        return Data(dest[0..<encodedCount])
    }

    private func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
