import CryptoKit
import Foundation

struct IGDBCredentials: Equatable, Sendable {
    let clientID: String
    let clientSecret: String

    var fingerprint: String {
        let input = Data("\(clientID):\(clientSecret)".utf8)
        let digest = SHA256.hash(data: input)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

enum IGDBCredentialSource: Equatable, Sendable {
    case customOverride
    case bundledConfig
    case missing

    var displayLabel: String {
        switch self {
        case .customOverride: "Connected (Custom)"
        case .bundledConfig: "Connected (Build Config)"
        case .missing: "Not Configured"
        }
    }
}

struct IGDBTimeToBeat: Equatable, Sendable {
    let gameID: Int
    let hastilySeconds: Int?
    let normallySeconds: Int?
    let completelySeconds: Int?

    init(
        gameID: Int,
        hastilySeconds: Int?,
        normallySeconds: Int?,
        completelySeconds: Int?
    ) {
        self.gameID = gameID
        self.hastilySeconds = hastilySeconds.flatMap { $0 > 0 ? $0 : nil }
        self.normallySeconds = normallySeconds.flatMap { $0 > 0 ? $0 : nil }
        self.completelySeconds = completelySeconds.flatMap { $0 > 0 ? $0 : nil }
    }

    var hasAnyValue: Bool {
        hastilySeconds != nil || normallySeconds != nil || completelySeconds != nil
    }
}

struct IGDBGameMetadata: Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let summary: String
    let developer: String
    let genres: String
    let platforms: [String]
    let releaseDate: Date?
    let releaseYear: Int?
    let coverURLString: String?
    let ttbHastilySeconds: Int?
    let ttbNormallySeconds: Int?
    let ttbCompletelySeconds: Int?

    func withTimeToBeat(_ ttb: IGDBTimeToBeat?) -> IGDBGameMetadata {
        guard let ttb else { return self }
        return IGDBGameMetadata(
            id: id,
            title: title,
            summary: summary,
            developer: developer,
            genres: genres,
            platforms: platforms,
            releaseDate: releaseDate,
            releaseYear: releaseYear,
            coverURLString: coverURLString,
            ttbHastilySeconds: ttb.hastilySeconds ?? ttbHastilySeconds,
            ttbNormallySeconds: ttb.normallySeconds ?? ttbNormallySeconds,
            ttbCompletelySeconds: ttb.completelySeconds ?? ttbCompletelySeconds
        )
    }

    var byline: String {
        var parts: [String] = []
        let dev = developer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !dev.isEmpty {
            parts.append(dev)
        }
        if let releaseYear {
            parts.append(String(releaseYear))
        }
        return parts.joined(separator: " · ")
    }

    var preferredTTBSeconds: Int? {
        ttbNormallySeconds ?? ttbHastilySeconds ?? ttbCompletelySeconds
    }

    var hasAnyTTB: Bool {
        ttbHastilySeconds != nil || ttbNormallySeconds != nil || ttbCompletelySeconds != nil
    }

    func ttbSeconds(for mode: TimeToBeatMode) -> Int? {
        switch mode {
        case .hastily: ttbHastilySeconds
        case .normally: ttbNormallySeconds
        case .completely: ttbCompletelySeconds
        }
    }
}

enum IGDBError: LocalizedError, Equatable, Sendable {
    case missingCredentials
    case invalidCredentials
    case rateLimited
    case notFound
    case httpError(statusCode: Int, message: String?)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            "IGDB is not configured. Add your Twitch Client ID and Client Secret in Settings or Secrets.xcconfig."
        case .invalidCredentials:
            "Twitch rejected your IGDB credentials. Double-check your Client ID and Client Secret."
        case .rateLimited:
            "IGDB rate limit reached. Please wait a moment and try again."
        case .notFound:
            "No matching game was found on IGDB."
        case .httpError(let statusCode, let message):
            if let message, !message.isEmpty {
                "IGDB request failed (HTTP \(statusCode)): \(message)"
            } else {
                "IGDB request failed (HTTP \(statusCode))."
            }
        case .decodingError(let details):
            "Could not parse IGDB response: \(details)"
        case .networkError(let details):
            "Network error while contacting IGDB: \(details)"
        }
    }
}

// MARK: - Raw API DTOs & Mapping

struct IGDBGameDTO: Decodable, Sendable {
    struct CoverDTO: Decodable, Sendable {
        let imageID: String?

        enum CodingKeys: String, CodingKey {
            case imageID = "image_id"
        }
    }

    struct NamedDTO: Decodable, Sendable {
        let name: String?
    }

    struct PlatformDTO: Decodable, Sendable {
        let name: String?
        let abbreviation: String?
    }

    struct InvolvedCompanyDTO: Decodable, Sendable {
        let company: NamedDTO?
        let developer: Bool?
        let publisher: Bool?
    }

    let id: Int
    let name: String
    let summary: String?
    let firstReleaseDate: Int64?
    let cover: CoverDTO?
    let genres: [NamedDTO]?
    let platforms: [PlatformDTO]?
    let involvedCompanies: [InvolvedCompanyDTO]?
    let versionParent: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case summary
        case firstReleaseDate = "first_release_date"
        case cover
        case genres
        case platforms
        case involvedCompanies = "involved_companies"
        case versionParent = "version_parent"
    }

    func toMetadata() -> IGDBGameMetadata {
        let utcReleaseDate = firstReleaseDate.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let releaseYear = utcReleaseDate.map { Self.utcCalendar.component(.year, from: $0) }
        // IGDB dates are midnight UTC. Keep the calendar day, not the instant, or games "release" the evening before.
        let releaseDate = utcReleaseDate.map { date in
            let day = Self.utcCalendar.dateComponents([.year, .month, .day], from: date)
            return Calendar.current.date(from: day) ?? date
        }

        let coverURLString: String?
        if let rawID = cover?.imageID?.trimmingCharacters(in: .whitespacesAndNewlines), !rawID.isEmpty {
            coverURLString = "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/\(rawID).jpg"
        } else {
            coverURLString = nil
        }

        let developer = Self.resolveDeveloper(from: involvedCompanies ?? [])
        let genreString = Self.deduplicated(
            (genres ?? []).compactMap { $0.name?.trimmingCharacters(in: .whitespacesAndNewlines) }
        ).joined(separator: ", ")

        let normalizedPlatforms = Self.deduplicated(
            (platforms ?? []).compactMap { Self.normalizePlatform(name: $0.name, abbreviation: $0.abbreviation) }
        )

        return IGDBGameMetadata(
            id: id,
            title: name.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: (summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            developer: developer,
            genres: genreString,
            platforms: normalizedPlatforms,
            releaseDate: releaseDate,
            releaseYear: releaseYear,
            coverURLString: coverURLString,
            ttbHastilySeconds: nil,
            ttbNormallySeconds: nil,
            ttbCompletelySeconds: nil
        )
    }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    private static func resolveDeveloper(from companies: [InvolvedCompanyDTO]) -> String {
        let developers = deduplicated(
            companies
                .filter { $0.developer == true }
                .compactMap { $0.company?.name?.trimmingCharacters(in: .whitespacesAndNewlines) }
        )
        if !developers.isEmpty {
            return developers.joined(separator: ", ")
        }

        let publishers = deduplicated(
            companies
                .filter { $0.publisher == true }
                .compactMap { $0.company?.name?.trimmingCharacters(in: .whitespacesAndNewlines) }
        )
        if !publishers.isEmpty {
            return publishers.joined(separator: ", ")
        }

        if let first = companies
            .compactMap({ $0.company?.name?.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty }) {
            return first
        }
        return ""
    }

    static func normalizePlatform(name: String?, abbreviation: String?) -> String? {
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch trimmedName {
        case "PlayStation 5": return "PS5"
        case "PlayStation 4": return "PS4"
        case "Nintendo Switch 2": return "Switch 2"
        case "Nintendo Switch": return "Switch"
        case "PC (Microsoft Windows)": return "PC"
        case "Mac": return "Mac"
        case "Xbox Series X|S": return "Xbox Series X"
        case "Xbox One": return "Xbox One"
        case "iOS": return "iOS"
        default: break
        }

        let trimmedAbbrev = abbreviation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedAbbrev.isEmpty {
            return trimmedAbbrev
        }
        return trimmedName.isEmpty ? nil : trimmedName
    }

    private static func deduplicated(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items where !item.isEmpty {
            let key = item.lowercased()
            if seen.insert(key).inserted {
                result.append(item)
            }
        }
        return result
    }
}

struct IGDBVideosDTO: Decodable, Sendable {
    struct VideoDTO: Decodable, Sendable {
        let name: String?
        let videoID: String?

        enum CodingKeys: String, CodingKey {
            case name
            case videoID = "video_id"
        }
    }

    struct ScreenshotDTO: Decodable, Sendable {
        let imageID: String?

        enum CodingKeys: String, CodingKey {
            case imageID = "image_id"
        }
    }

    let id: Int
    let videos: [VideoDTO]?
    let screenshots: [ScreenshotDTO]?

    var screenshotIDs: [String] {
        (screenshots ?? []).compactMap(\.imageID)
    }

    var trailers: [GameTrailer] {
        (videos ?? []).compactMap { video in
            video.videoID.map { GameTrailer(id: $0, name: video.name ?? "") }
        }
    }
}

struct IGDBTimeToBeatDTO: Decodable, Sendable {
    let gameID: Int
    let hastily: Int?
    let normally: Int?
    let completely: Int?

    enum CodingKeys: String, CodingKey {
        case gameID = "game_id"
        case hastily
        case normally
        case completely
    }

    func toModel() -> IGDBTimeToBeat {
        IGDBTimeToBeat(
            gameID: gameID,
            hastilySeconds: hastily,
            normallySeconds: normally,
            completelySeconds: completely
        )
    }
}

// MARK: - GameEntry Integration

extension GameEntry {
    func applyIGDBMetadata(_ metadata: IGDBGameMetadata) {
        igdbId = metadata.id

        if let coverURL = metadata.coverURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
           !coverURL.isEmpty {
            coverURLString = coverURL
        }

        let incomingDeveloper = metadata.developer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !incomingDeveloper.isEmpty {
            developer = incomingDeveloper
        }

        let incomingGenres = metadata.genres.trimmingCharacters(in: .whitespacesAndNewlines)
        if !incomingGenres.isEmpty {
            genres = incomingGenres
        }

        let incomingSummary = metadata.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !incomingSummary.isEmpty {
            summary = incomingSummary
        }

        if let incomingReleaseDate = metadata.releaseDate {
            releaseDate = incomingReleaseDate
        }

        if let incomingReleaseYear = metadata.releaseYear {
            releaseYear = incomingReleaseYear
        }

        if let hastily = metadata.ttbHastilySeconds, hastily > 0 {
            ttbHastilySeconds = hastily
        }
        if let normally = metadata.ttbNormallySeconds, normally > 0 {
            ttbNormallySeconds = normally
        }
        if let completely = metadata.ttbCompletelySeconds, completely > 0 {
            ttbCompletelySeconds = completely
        }

        if platform.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let firstPlatform = metadata.platforms.first {
            platform = firstPlatform
        }

        updatedAt = .now
    }
}
