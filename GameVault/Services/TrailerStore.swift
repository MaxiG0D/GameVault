import Foundation
import Observation

enum TrailerSettings {
    static let showsTitlesKey = "trailers.showsTitles"
}

/// A YouTube video IGDB lists for a game.
struct GameTrailer: Codable, Hashable, Identifiable, Sendable {
    /// The YouTube video id.
    let id: String
    let name: String

    var youTubeURL: URL? { URL(string: "https://www.youtube.com/watch?v=\(id)") }

    /// Sharpest first. Not every video has the large picture.
    var thumbnailURLStrings: [String] {
        ["https://i.ytimg.com/vi/\(id)/hq720.jpg", "https://i.ytimg.com/vi/\(id)/mqdefault.jpg"]
    }

    @discardableResult
    func loadThumbnail() async -> PlatformImage? {
        for urlString in thumbnailURLStrings {
            if let image = await CoverImageCache.shared.loadImage(from: urlString) { return image }
        }
        return nil
    }

    /// The full title YouTube shows for the video.
    func loadYouTubeTitle() async throws -> String {
        struct Reply: Decodable { let title: String }
        var components = URLComponents(string: "https://www.youtube.com/oembed")!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(id)")
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        return try JSONDecoder().decode(Reply.self, from: data).title
    }

    /// Lower plays first. Nil when the video is not a trailer.
    private var rank: Int? {
        let name = name.lowercased()
        guard ["trailer", "teaser", "cinematic"].contains(where: name.contains) else { return nil }
        if name.contains("launch") { return 0 }
        if name.contains("announce") { return 1 }
        if name.contains("accolades") { return 7 }
        if name.contains("teaser") { return 6 }
        if name.contains("release date") { return 5 }
        if name.contains("cinematic") { return 3 }
        // Gameplay trailers are often long showcases.
        if name.contains("gameplay") { return 4 }
        return 2
    }

    /// Only trailers, the best one to start with first.
    static func ranked(_ videos: [GameTrailer]) -> [GameTrailer] {
        var seen = Set<String>()
        return videos
            .filter { $0.isValidID && seen.insert($0.id).inserted }
            .enumerated()
            .compactMap { offset, video in video.rank.map { (rank: $0, offset: offset, video: video) } }
            .sorted { ($0.rank, $0.offset) < ($1.rank, $1.offset) }
            .map(\.video)
    }

    /// The id ends up in a script, so nothing but YouTube's own alphabet gets through.
    private var isValidID: Bool {
        !id.isEmpty && id.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"): true
            default: false
            }
        }
    }
}

/// What IGDB has to show for a game besides its cover.
struct GameMedia: Equatable, Sendable {
    var trailers: [GameTrailer] = []
    /// IGDB image ids.
    var screenshots: [String] = []

    var isEmpty: Bool { trailers.isEmpty && screenshots.isEmpty }
}

/// Which games have trailers and screenshots. Kept on disk, so a page knows whether to show its button before it opens.
@MainActor @Observable
final class TrailerStore {
    static let shared = TrailerStore()

    private struct Entry: Codable {
        var trailers: [GameTrailer]
        /// Optional, because files from before screenshots don't have it.
        var screenshots: [String]?
        var fetchedAt: Date
    }

    private struct Saved: Codable {
        var games: [Int: Entry] = [:]
        /// Videos whose owner only allows them on YouTube.
        var blocked: Set<String> = []
        /// Short titles by video id. Optional, because files from before titles don't have it.
        var titles: [String: String]?
    }

    typealias Fetch = @Sendable ([Int]) async throws -> [Int: GameMedia]
    typealias FetchTitle = @Sendable (GameTrailer) async throws -> String

    private static let maxAge: TimeInterval = 24 * 3600

    private var saved: Saved
    @ObservationIgnored private var inFlight: Set<Int> = []
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let fetchTitle: FetchTitle
    @ObservationIgnored private let now: () -> Date

    init(
        fileURL: URL = URL.cachesDirectory.appending(path: "Trailers.json"),
        fetch: @escaping Fetch = { try await IGDBClient.shared.fetchMedia(gameIDs: $0) },
        fetchTitle: @escaping FetchTitle = { try await $0.loadYouTubeTitle() },
        now: @escaping () -> Date = { .now }
    ) {
        self.fileURL = fileURL
        self.fetch = fetch
        self.fetchTitle = fetchTitle
        self.now = now
        saved = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    func trailers(for igdbID: Int?) -> [GameTrailer] {
        guard let igdbID, let entry = saved.games[igdbID] else { return [] }
        return entry.trailers.filter { !saved.blocked.contains($0.id) }
    }

    func media(for igdbID: Int?) -> GameMedia {
        guard let igdbID, let entry = saved.games[igdbID] else { return GameMedia() }
        return GameMedia(trailers: trailers(for: igdbID), screenshots: entry.screenshots ?? [])
    }

    /// Whether IGDB has answered for this game, even with nothing.
    func knows(_ igdbID: Int) -> Bool {
        saved.games[igdbID]?.screenshots != nil
    }

    func refresh(_ igdbIDs: [Int]) async {
        let date = now()
        let due = Set(igdbIDs).filter { id in
            guard !inFlight.contains(id) else { return false }
            return saved.games[id].map { $0.screenshots == nil || date.timeIntervalSince($0.fetchedAt) > Self.maxAge } ?? true
        }
        guard !due.isEmpty else { return }
        inFlight.formUnion(due)
        defer { inFlight.subtract(due) }
        // Offline or misconfigured: whatever was saved still stands.
        guard let fresh = try? await fetch(due.sorted()) else { return }
        for id in due {
            saved.games[id] = Entry(trailers: fresh[id]?.trailers ?? [], screenshots: fresh[id]?.screenshots ?? [], fetchedAt: date)
        }
        save()
    }

    func title(for trailer: GameTrailer) -> String {
        saved.titles?[trailer.id] ?? TrailerTitle.short(igdbName: trailer.name)
    }

    /// Many of IGDB's names are just "Trailer", so the titles come from YouTube. They land together, not one by one.
    func refreshTitles(_ trailers: [GameTrailer], game: String) async {
        let missing = trailers.filter { saved.titles?[$0.id] == nil }
        guard !missing.isEmpty else { return }
        let found = await withTaskGroup(of: (String, String)?.self) { group in
            for trailer in missing {
                group.addTask { [fetchTitle] in
                    guard let title = try? await fetchTitle(trailer) else { return nil }
                    return (trailer.id, TrailerTitle.short(youTubeTitle: title, game: game, igdbName: trailer.name))
                }
            }
            var found: [String: String] = [:]
            for await case let (id, title)? in group { found[id] = title }
            return found
        }
        guard !found.isEmpty else { return }
        saved.titles = (saved.titles ?? [:]).merging(found) { $1 }
        save()
    }

    func markBlocked(_ trailer: GameTrailer) {
        guard saved.blocked.insert(trailer.id).inserted else { return }
        save()
    }

    private func save() {
        try? JSONEncoder().encode(saved).write(to: fileURL, options: .atomic)
    }
}

extension GameEntry {
    @MainActor var trailers: [GameTrailer] {
        TrailerStore.shared.trailers(for: igdbId)
    }
}
