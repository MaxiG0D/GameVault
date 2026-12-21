import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct LibraryBackupPayload: Codable, Sendable {
    struct SessionDTO: Codable, Sendable {
        let id: UUID
        let date: Date
        let durationSeconds: Int
        let note: String
    }

    struct GameDTO: Codable, Sendable {
        let id: UUID
        let igdbId: Int?
        let title: String
        let platform: String
        let status: String
        let releaseYear: Int?
        let releaseDate: Date?
        let developer: String
        let genres: String
        let summary: String
        let coverURLString: String?
        let ttbHastilySeconds: Int?
        let ttbNormallySeconds: Int?
        let ttbCompletelySeconds: Int?
        let ttbCustomSeconds: Int?
        let preferredTTBMode: String
        let manualPlaytimeAdjustmentSeconds: Int
        let totalPlaytimeSeconds: Int
        let rating: Int?
        let reviewText: String
        let queueOrder: Int
        let startedAt: Date?
        let finishedAt: Date?
        let lastPlayedAt: Date?
        let addedAt: Date
        let sessions: [SessionDTO]
    }

    let version: String
    let exportedAt: Date
    let games: [GameDTO]
}

enum LibraryExporter {
    static let csvHeaders = [
        "title",
        "platform",
        "status",
        "rating",
        "hours_played",
        "ttb_hours",
        "started_at",
        "finished_at",
        "last_played_at",
        "release_year",
        "developer",
        "genres",
        "review",
        "cover_url",
        "igdb_id"
    ]

    static func exportJSONData(games: [GameEntry]) throws -> Data {
        let sorted = games.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        let dtos = sorted.map { game in
            LibraryBackupPayload.GameDTO(
                id: game.id,
                igdbId: game.igdbId,
                title: game.title,
                platform: game.platform,
                status: game.status.rawValue,
                releaseYear: game.releaseYear,
                releaseDate: game.releaseDate,
                developer: game.developer,
                genres: game.genres,
                summary: game.summary,
                coverURLString: game.coverURLString,
                ttbHastilySeconds: game.ttbHastilySeconds,
                ttbNormallySeconds: game.ttbNormallySeconds,
                ttbCompletelySeconds: game.ttbCompletelySeconds,
                ttbCustomSeconds: game.ttbCustomSeconds,
                preferredTTBMode: game.preferredTTBMode.rawValue,
                manualPlaytimeAdjustmentSeconds: game.manualPlaytimeAdjustmentSeconds,
                totalPlaytimeSeconds: game.totalPlaytimeSeconds,
                rating: game.rating,
                reviewText: game.reviewText,
                queueOrder: game.queueOrder,
                startedAt: game.startedAt,
                finishedAt: game.finishedAt,
                lastPlayedAt: game.lastPlayedAt,
                addedAt: game.addedAt,
                sessions: game.sortedSessions.map { session in
                    LibraryBackupPayload.SessionDTO(
                        id: session.id,
                        date: session.date,
                        durationSeconds: session.durationSeconds,
                        note: session.note
                    )
                }
            )
        }

        let payload = LibraryBackupPayload(
            version: "1.0",
            exportedAt: .now,
            games: dtos
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    static func exportCSVData(games: [GameEntry]) -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        let sorted = games.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        let rows: [[String]] = sorted.map { game in
            let ratingText: String = game.rating.map { String($0) } ?? ""
            let playedText = String(format: "%.2f", game.totalPlaytimeHours)
            let ttbText: String = game.effectiveTTBHours.map { String(format: "%.2f", $0) } ?? ""
            let startedText: String = game.startedAt.map { formatter.string(from: $0) } ?? ""
            let finishedText: String = game.finishedAt.map { formatter.string(from: $0) } ?? ""
            let lastPlayedText: String = game.lastPlayedAt.map { formatter.string(from: $0) } ?? ""
            let yearText: String = game.releaseYear.map { String($0) } ?? ""
            let coverText = game.coverURLString ?? ""
            let igdbText: String = game.igdbId.map { String($0) } ?? ""

            return [
                game.title,
                game.platform,
                game.status.displayName,
                ratingText,
                playedText,
                ttbText,
                startedText,
                finishedText,
                lastPlayedText,
                yearText,
                game.developer,
                game.genres,
                game.reviewText,
                coverText,
                igdbText
            ]
        }

        let csv = CSVParser.encode(headers: csvHeaders, rows: rows)
        return Data(csv.utf8)
    }
}

struct GameVaultExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }

    let data: Data
    let contentType: UTType

    init(data: Data, contentType: UTType) {
        self.data = data
        self.contentType = contentType
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
        self.contentType = configuration.contentType
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
