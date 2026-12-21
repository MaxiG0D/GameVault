import Foundation
import SwiftData
import Testing
@testable import GameVault

private final class MockCredentialProvider: IGDBCredentialProviding, @unchecked Sendable {
    private let lock = NSLock()
    var credentials: IGDBCredentials?
    var source: IGDBCredentialSource
    var storedToken: IGDBAccessToken?
    var storedFingerprint: String?
    var clearCount = 0

    init(
        credentials: IGDBCredentials? = IGDBCredentials(clientID: "cid", clientSecret: "csecret"),
        source: IGDBCredentialSource = .bundledConfig
    ) {
        self.credentials = credentials
        self.source = source
    }

    func resolveCredentials() -> (credentials: IGDBCredentials?, source: IGDBCredentialSource) {
        lock.withLock { (credentials, source) }
    }

    func loadCachedToken(forFingerprint fingerprint: String) -> IGDBAccessToken? {
        lock.withLock {
            guard storedFingerprint == fingerprint else { return nil }
            return storedToken
        }
    }

    func saveCachedToken(_ token: IGDBAccessToken, forFingerprint fingerprint: String) {
        lock.withLock {
            storedToken = token
            storedFingerprint = fingerprint
        }
    }

    func clearCachedToken() {
        lock.withLock {
            storedToken = nil
            storedFingerprint = nil
            clearCount += 1
        }
    }
}

private final class MockHTTPTransport: IGDBHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: @Sendable (URLRequest, Int) throws -> (Data, HTTPURLResponse)
    private(set) var recordedRequests: [URLRequest] = []

    init(handler: @escaping @Sendable (URLRequest, Int) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let index = lock.withLock { () -> Int in
            let current = recordedRequests.count
            recordedRequests.append(request)
            return current
        }
        return try handler(request, index)
    }

    func requestCount(matching pathSubstring: String) -> Int {
        lock.withLock {
            recordedRequests.filter { $0.url?.absoluteString.contains(pathSubstring) == true }.count
        }
    }

    func lastRequest(matching pathSubstring: String) -> URLRequest? {
        lock.withLock {
            recordedRequests.last { $0.url?.absoluteString.contains(pathSubstring) == true }
        }
    }
}

private final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var currentDate: Date
    private var currentUptime: TimeInterval
    private(set) var recordedSleeps: [TimeInterval] = []

    init(date: Date = Date(timeIntervalSince1970: 1_760_000_000), uptime: TimeInterval = 100.0) {
        self.currentDate = date
        self.currentUptime = uptime
    }

    func date() -> Date {
        lock.withLock { currentDate }
    }

    func advanceDate(by seconds: TimeInterval) {
        lock.withLock { currentDate = currentDate.addingTimeInterval(seconds) }
    }

    func uptime() -> TimeInterval {
        lock.withLock { currentUptime }
    }

    func sleep(_ seconds: TimeInterval) {
        lock.withLock {
            recordedSleeps.append(seconds)
            currentUptime += seconds
        }
    }
}

private func makeHTTPResponse(url: URL, statusCode: Int) -> HTTPURLResponse {
    HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
}

@MainActor
struct IGDBClientTests {
    @Test func tokenCachingAndRefreshOnExpiry() async throws {
        let creds = MockCredentialProvider()
        let clock = FakeClock()
        let tokenCalls = Counter()

        let transport = MockHTTPTransport { request, _ in
            let url = request.url!
            if url.host == "id.twitch.tv" {
                let n = tokenCalls.next()
                let json = #"{"access_token":"tok-\#(n)","expires_in":3600}"#
                return (Data(json.utf8), makeHTTPResponse(url: url, statusCode: 200))
            }
            return (Data("[]".utf8), makeHTTPResponse(url: url, statusCode: 200))
        }

        let client = IGDBClient(
            credentialProvider: creds,
            transport: transport,
            rateLimiter: IGDBRateLimiter(maxRequests: 10, window: 1.0, now: { clock.uptime() }, sleep: { _ in }),
            now: { clock.date() }
        )

        try await client.verifyConnection()
        try await client.verifyConnection()
        #expect(transport.requestCount(matching: "oauth2/token") == 1)

        // Move past the 5-minute refresh buffer (3600 - 300 = 3300s).
        clock.advanceDate(by: 3400)
        try await client.verifyConnection()
        #expect(transport.requestCount(matching: "oauth2/token") == 2)
    }

    @Test func retriesOnceOnUnauthorizedToken() async throws {
        let creds = MockCredentialProvider()
        let clock = FakeClock()
        let tokenCalls = Counter()
        let igdbCalls = Counter()

        let transport = MockHTTPTransport { request, _ in
            let url = request.url!
            if url.host == "id.twitch.tv" {
                let n = tokenCalls.next()
                let json = #"{"access_token":"tok-\#(n)","expires_in":3600}"#
                return (Data(json.utf8), makeHTTPResponse(url: url, statusCode: 200))
            }
            let call = igdbCalls.next()
            if call == 1 {
                return (Data(#"{"message":"Invalid token"}"#.utf8), makeHTTPResponse(url: url, statusCode: 401))
            }
            return (Data("[]".utf8), makeHTTPResponse(url: url, statusCode: 200))
        }

        let client = IGDBClient(
            credentialProvider: creds,
            transport: transport,
            rateLimiter: IGDBRateLimiter(maxRequests: 10, window: 1.0, now: { clock.uptime() }, sleep: { _ in }),
            now: { clock.date() }
        )

        try await client.verifyConnection()
        #expect(transport.requestCount(matching: "oauth2/token") == 2)
        #expect(creds.clearCount == 1)
        let lastAuth = transport.lastRequest(matching: "/v4/games")?.value(forHTTPHeaderField: "Authorization")
        #expect(lastAuth == "Bearer tok-2")
    }

    @Test func invalidCredentialsAndMissingCredentialsMapToErrors() async {
        let missingCreds = MockCredentialProvider(credentials: nil, source: .missing)
        let unusedTransport = MockHTTPTransport { request, _ in
            (Data("[]".utf8), makeHTTPResponse(url: request.url!, statusCode: 200))
        }
        let missingClient = IGDBClient(credentialProvider: missingCreds, transport: unusedTransport)

        await #expect(throws: IGDBError.missingCredentials) {
            try await missingClient.verifyConnection()
        }

        let invalidCreds = MockCredentialProvider()
        let forbiddenTransport = MockHTTPTransport { request, _ in
            (Data(#"{"status":403,"message":"invalid client secret"}"#.utf8), makeHTTPResponse(url: request.url!, statusCode: 403))
        }
        let invalidClient = IGDBClient(credentialProvider: invalidCreds, transport: forbiddenTransport)

        await #expect(throws: IGDBError.invalidCredentials) {
            try await invalidClient.verifyConnection()
        }
    }

    @Test func searchGamesDecodesMetadataAndMergesTTB() async throws {
        // 2025-01-01T00:00:00Z — ensures UTC calendar avoids off-by-one year in negative timezones.
        let janFirst2025: Int64 = 1_735_689_600
        let gamesJSON = """
        [
          {
            "id": 250616,
            "name": "Hades II",
            "summary": "Battle beyond the Underworld.",
            "first_release_date": \(janFirst2025),
            "cover": { "image_id": "co8a1b" },
            "genres": [{ "name": "Action" }, { "name": "Roguelike" }, { "name": "Action" }],
            "platforms": [
              { "name": "PC (Microsoft Windows)", "abbreviation": "PC" },
              { "name": "Nintendo Switch 2", "abbreviation": "NS2" },
              { "name": "PlayStation 5", "abbreviation": "PS5" }
            ],
            "involved_companies": [
              { "company": { "name": "Some Publisher" }, "developer": false, "publisher": true },
              { "company": { "name": "Supergiant Games" }, "developer": true, "publisher": true }
            ]
          },
          {
            "id": 999,
            "name": "Publisher Fallback Game",
            "involved_companies": [
              { "company": { "name": "Fallback Publisher" }, "developer": false, "publisher": true }
            ]
          }
        ]
        """

        let ttbJSON = """
        [
          { "game_id": 250616, "hastily": 54000, "normally": 90000, "completely": 216000 },
          { "game_id": 999, "hastily": 0, "normally": null, "completely": -10 }
        ]
        """

        let creds = MockCredentialProvider()
        let transport = MockHTTPTransport { request, _ in
            let url = request.url!
            if url.host == "id.twitch.tv" {
                return (Data(#"{"access_token":"tok","expires_in":3600}"#.utf8), makeHTTPResponse(url: url, statusCode: 200))
            }
            if url.path.hasSuffix("/game_time_to_beats") {
                return (Data(ttbJSON.utf8), makeHTTPResponse(url: url, statusCode: 200))
            }
            return (Data(gamesJSON.utf8), makeHTTPResponse(url: url, statusCode: 200))
        }

        let client = IGDBClient(
            credentialProvider: creds,
            transport: transport,
            rateLimiter: IGDBRateLimiter(maxRequests: 10, window: 1.0, sleep: { _ in })
        )

        let results = try await client.searchGames(query: "Hades II")
        #expect(results.count == 2)

        let hades = results[0]
        #expect(hades.id == 250616)
        #expect(hades.title == "Hades II")
        #expect(hades.developer == "Supergiant Games")
        #expect(hades.releaseYear == 2025)
        #expect(hades.genres == "Action, Roguelike")
        #expect(hades.platforms == ["PC", "Switch 2", "PS5"])
        #expect(hades.coverURLString == "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/co8a1b.jpg")
        #expect(hades.ttbHastilySeconds == 54000)
        #expect(hades.ttbNormallySeconds == 90000)
        #expect(hades.ttbCompletelySeconds == 216000)

        let fallback = results[1]
        #expect(fallback.developer == "Fallback Publisher")
        #expect(fallback.ttbHastilySeconds == nil)
        #expect(fallback.ttbNormallySeconds == nil)
        #expect(fallback.ttbCompletelySeconds == nil)
    }

    @Test func escapeAPICalypseStringHandlesQuotesBackslashesAndNewlines() {
        let raw = "  Baldur's \"Gate\" \\ 3\nSpecial\tEdition  "
        let escaped = IGDBClient.escapeAPICalypseString(raw)
        #expect(escaped == #"Baldur's \"Gate\" \\ 3 Special Edition"#)
    }

    @Test func rateLimiterEnforcesFourRequestsPerWindow() async throws {
        let clock = FakeClock(uptime: 10.0)
        let limiter = IGDBRateLimiter(
            maxRequests: 4,
            window: 1.05,
            now: { clock.uptime() },
            sleep: { seconds in clock.sleep(seconds) }
        )

        // Stagger initial 4 requests across the window so each subsequent request waits for the oldest slot.
        for index in 0..<4 {
            try await limiter.acquire()
            if index < 3 {
                clock.sleep(0.2)
            }
        }
        #expect(clock.recordedSleeps.count == 3) // Only the test's own stagger steps so far.

        let sleepsBeforeOverflow = clock.recordedSleeps.count
        try await limiter.acquire() // waits until 10.0 + 1.05 = 11.05 (0.45s from 10.6)
        try await limiter.acquire() // waits until 10.2 + 1.05 = 11.25 (0.20s from 11.05)

        let overflowSleeps = Array(clock.recordedSleeps.dropFirst(sleepsBeforeOverflow))
        #expect(overflowSleeps.count == 2)
        #expect(abs(overflowSleeps[0] - 0.45) < 0.001)
        #expect(abs(overflowSleeps[1] - 0.20) < 0.001)
    }

    @Test func applyIGDBMetadataPreservesUserFieldsAndBackfillsMissing() throws {
        let container = SharedModelContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        let game = GameEntry(
            title: "My Custom Title",
            platform: "Steam Deck",
            status: .completed,
            ttbCustomSeconds: 18 * 3600,
            manualPlaytimeAdjustmentSeconds: 10 * 3600,
            rating: 9,
            reviewText: "Fantastic game."
        )
        context.insert(game)
        game.logSession(durationSeconds: 3600, note: "Finale", in: context)

        let releaseDate = Date(timeIntervalSince1970: 1_735_689_600)
        let metadata = IGDBGameMetadata(
            id: 42,
            title: "Different IGDB Title",
            summary: "Epic adventure.",
            developer: "Studio A",
            genres: "Adventure, RPG",
            platforms: ["PC", "PS5"],
            releaseDate: releaseDate,
            releaseYear: 2025,
            coverURLString: "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/co123.jpg",
            ttbHastilySeconds: 36000,
            ttbNormallySeconds: 54000,
            ttbCompletelySeconds: 90000
        )

        game.applyIGDBMetadata(metadata)

        #expect(game.igdbId == 42)
        #expect(game.coverURLString == metadata.coverURLString)
        #expect(game.developer == "Studio A")
        #expect(game.genres == "Adventure, RPG")
        #expect(game.summary == "Epic adventure.")
        #expect(game.releaseDate == releaseDate)
        #expect(game.releaseYear == 2025)
        #expect(game.ttbHastilySeconds == 36000)
        #expect(game.ttbNormallySeconds == 54000)
        #expect(game.ttbCompletelySeconds == 90000)

        // User-owned fields must remain untouched.
        #expect(game.title == "My Custom Title")
        #expect(game.platform == "Steam Deck")
        #expect(game.status == .completed)
        #expect(game.rating == 9)
        #expect(game.reviewText == "Fantastic game.")
        #expect(game.manualPlaytimeAdjustmentSeconds == 10 * 3600)
        #expect(game.sessionPlaytimeSeconds == 3600)
        #expect(game.ttbCustomSeconds == 18 * 3600)

        // Empty platform should be backfilled.
        let emptyPlatformGame = GameEntry(title: "No Platform", platform: "  ")
        emptyPlatformGame.applyIGDBMetadata(metadata)
        #expect(emptyPlatformGame.platform == "PC")
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.withLock {
            value += 1
            return value
        }
    }
}
