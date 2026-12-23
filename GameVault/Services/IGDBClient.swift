import Foundation

protocol IGDBHTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

struct URLSessionIGDBTransport: IGDBHTTPTransport {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

actor IGDBClient {
    static let shared = IGDBClient()

    private static let tokenURL = URL(string: "https://id.twitch.tv/oauth2/token")!
    private static let apiBaseURL = URL(string: "https://api.igdb.com/v4")!
    private static let tokenRefreshBuffer: TimeInterval = 300
    private static let gameFields = """
    id, name, summary, first_release_date, cover.image_id, genres.name, platforms.name, platforms.abbreviation, involved_companies.company.name, involved_companies.developer, involved_companies.publisher, version_parent
    """

    private struct TwitchTokenResponse: Decodable {
        let accessToken: String
        let expiresIn: TimeInterval

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiresIn = "expires_in"
        }
    }

    private let credentialProvider: any IGDBCredentialProviding
    private let transport: any IGDBHTTPTransport
    private let rateLimiter: IGDBRateLimiter
    private let now: @Sendable () -> Date
    private let retrySleep: @Sendable (TimeInterval) async throws -> Void

    private var cachedToken: IGDBAccessToken?
    private var cachedFingerprint: String?
    private var inFlightTokenTask: Task<IGDBAccessToken, Error>?
    private var inFlightFingerprint: String?

    init(
        credentialProvider: any IGDBCredentialProviding = IGDBCredentialStore.shared,
        transport: any IGDBHTTPTransport = URLSessionIGDBTransport(),
        rateLimiter: IGDBRateLimiter = IGDBRateLimiter(),
        now: @escaping @Sendable () -> Date = { .now },
        retrySleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            guard seconds > 0 else { return }
            try await Task.sleep(for: .seconds(seconds))
        }
    ) {
        self.credentialProvider = credentialProvider
        self.transport = transport
        self.rateLimiter = rateLimiter
        self.now = now
        self.retrySleep = retrySleep
    }

    // MARK: - Public API

    func searchGames(query: String, limit: Int = 15) async throws -> [IGDBGameMetadata] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        let escaped = Self.escapeAPICalypseString(trimmed)
        let clampedLimit = max(1, min(50, limit))

        let primaryQuery = "search \"\(escaped)\"; fields \(Self.gameFields); where version_parent = null; limit \(clampedLimit);"
        var games = try await fetchGames(apicalypseBody: primaryQuery)

        if games.isEmpty {
            let fallbackQuery = "search \"\(escaped)\"; fields \(Self.gameFields); limit \(clampedLimit);"
            games = try await fetchGames(apicalypseBody: fallbackQuery)
        }

        guard !games.isEmpty else { return [] }

        let ttbMap = (try? await fetchTimeToBeats(gameIDs: games.map(\.id))) ?? [:]
        return games.map { $0.withTimeToBeat(ttbMap[$0.id]) }
    }

    func popularGames(limit: Int = 24) async throws -> [IGDBGameMetadata] {
        let now = Int(Date.now.timeIntervalSince1970)
        let yearAgo = now - 365 * 86_400
        let query = "fields \(Self.gameFields); where version_parent = null & cover != null & first_release_date > \(yearAgo) & first_release_date < \(now) & total_rating_count > 5; sort total_rating_count desc; limit \(limit);"
        let games = try await fetchGames(apicalypseBody: query)
        guard !games.isEmpty else { return [] }

        let ttbMap = (try? await fetchTimeToBeats(gameIDs: games.map(\.id))) ?? [:]
        return games.map { $0.withTimeToBeat(ttbMap[$0.id]) }
    }

    func fetchGame(id: Int) async throws -> IGDBGameMetadata {
        let query = "fields \(Self.gameFields); where id = \(id); limit 1;"
        let games = try await fetchGames(apicalypseBody: query)
        guard let game = games.first else {
            throw IGDBError.notFound
        }

        let ttbMap = (try? await fetchTimeToBeats(gameIDs: [id])) ?? [:]
        return game.withTimeToBeat(ttbMap[id])
    }

    func fetchTimeToBeats(gameIDs: [Int]) async throws -> [Int: IGDBTimeToBeat] {
        let uniqueIDs = Array(Set(gameIDs.filter { $0 > 0 })).sorted()
        guard !uniqueIDs.isEmpty else { return [:] }

        let idList = uniqueIDs.map(String.init).joined(separator: ",")
        let limit = max(1, min(500, uniqueIDs.count))
        let body = "fields game_id, hastily, normally, completely; where game_id = (\(idList)); limit \(limit);"

        let data = try await performIGDBRequest(endpoint: "game_time_to_beats", body: body)
        let dtos: [IGDBTimeToBeatDTO]
        do {
            dtos = try JSONDecoder().decode([IGDBTimeToBeatDTO].self, from: data)
        } catch {
            throw IGDBError.decodingError(error.localizedDescription)
        }

        var map: [Int: IGDBTimeToBeat] = [:]
        map.reserveCapacity(dtos.count)
        for dto in dtos {
            map[dto.gameID] = dto.toModel()
        }
        return map
    }

    func fetchMedia(gameIDs: [Int]) async throws -> [Int: GameMedia] {
        let uniqueIDs = Array(Set(gameIDs.filter { $0 > 0 })).sorted()
        var map: [Int: GameMedia] = [:]
        for start in stride(from: 0, to: uniqueIDs.count, by: 500) {
            let ids = uniqueIDs[start..<min(start + 500, uniqueIDs.count)]
            let body = "fields videos.name, videos.video_id, screenshots.image_id; where id = (\(ids.map(String.init).joined(separator: ","))); limit \(ids.count);"
            let data = try await performIGDBRequest(endpoint: "games", body: body)
            do {
                for dto in try JSONDecoder().decode([IGDBVideosDTO].self, from: data) {
                    map[dto.id] = GameMedia(trailers: GameTrailer.ranked(dto.trailers), screenshots: dto.screenshotIDs)
                }
            } catch {
                throw IGDBError.decodingError(error.localizedDescription)
            }
        }
        return map
    }

    func verifyConnection() async throws {
        _ = try await performIGDBRequest(endpoint: "games", body: "fields id; limit 1;")
    }

    func invalidateCachedToken() {
        cachedToken = nil
        cachedFingerprint = nil
        inFlightTokenTask?.cancel()
        inFlightTokenTask = nil
        inFlightFingerprint = nil
        credentialProvider.clearCachedToken()
    }

    static func escapeAPICalypseString(_ raw: String) -> String {
        raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    // MARK: - Requests & OAuth2 Token Caching

    private func fetchGames(apicalypseBody: String) async throws -> [IGDBGameMetadata] {
        let data = try await performIGDBRequest(endpoint: "games", body: apicalypseBody)
        let dtos: [IGDBGameDTO]
        do {
            dtos = try JSONDecoder().decode([IGDBGameDTO].self, from: data)
        } catch {
            throw IGDBError.decodingError(error.localizedDescription)
        }
        return dtos.map { $0.toMetadata() }
    }

    private func performIGDBRequest(endpoint: String, body: String) async throws -> Data {
        guard let credentials = credentialProvider.resolveCredentials().credentials else {
            throw IGDBError.missingCredentials
        }

        var didRetryUnauthorized = false
        var didRetryRateLimited = false

        while true {
            try Task.checkCancellation()
            let token = try await validAccessToken(for: credentials)
            try await rateLimiter.acquire()

            let url = Self.apiBaseURL.appendingPathComponent(endpoint)
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue(credentials.clientID, forHTTPHeaderField: "Client-ID")
            request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)

            let (data, response) = try await sendRequest(request)
            let statusCode = response.statusCode

            if (200...299).contains(statusCode) {
                return data
            }

            if statusCode == 401 && !didRetryUnauthorized {
                didRetryUnauthorized = true
                invalidateCachedToken()
                continue
            }

            if statusCode == 401 || statusCode == 403 {
                throw IGDBError.invalidCredentials
            }

            if statusCode == 429 {
                if !didRetryRateLimited {
                    didRetryRateLimited = true
                    try await retrySleep(0.35)
                    continue
                }
                throw IGDBError.rateLimited
            }

            let message = Self.extractErrorMessage(from: data)
            throw IGDBError.httpError(statusCode: statusCode, message: message)
        }
    }

    private func validAccessToken(for credentials: IGDBCredentials) async throws -> IGDBAccessToken {
        let fingerprint = credentials.fingerprint
        let currentDate = now()

        if cachedFingerprint == fingerprint,
           let cachedToken,
           cachedToken.expiresAt > currentDate.addingTimeInterval(Self.tokenRefreshBuffer) {
            return cachedToken
        }

        if let persisted = credentialProvider.loadCachedToken(forFingerprint: fingerprint),
           persisted.expiresAt > currentDate.addingTimeInterval(Self.tokenRefreshBuffer) {
            cachedToken = persisted
            cachedFingerprint = fingerprint
            return persisted
        }

        if let inFlightTokenTask, inFlightFingerprint == fingerprint {
            return try await inFlightTokenTask.value
        }

        inFlightTokenTask?.cancel()
        let transport = self.transport
        let nowProvider = self.now
        let task = Task<IGDBAccessToken, Error> {
            try await Self.fetchNewAccessToken(
                credentials: credentials,
                transport: transport,
                now: nowProvider
            )
        }
        inFlightTokenTask = task
        inFlightFingerprint = fingerprint

        do {
            let token = try await task.value
            if inFlightFingerprint == fingerprint {
                cachedToken = token
                cachedFingerprint = fingerprint
                credentialProvider.saveCachedToken(token, forFingerprint: fingerprint)
                inFlightTokenTask = nil
                inFlightFingerprint = nil
            }
            return token
        } catch {
            if inFlightFingerprint == fingerprint {
                inFlightTokenTask = nil
                inFlightFingerprint = nil
            }
            throw error
        }
    }

    private static func fetchNewAccessToken(
        credentials: IGDBCredentials,
        transport: any IGDBHTTPTransport,
        now: @Sendable () -> Date
    ) async throws -> IGDBAccessToken {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let encodedID = formURLEncode(credentials.clientID)
        let encodedSecret = formURLEncode(credentials.clientSecret)
        let bodyString = "client_id=\(encodedID)&client_secret=\(encodedSecret)&grant_type=client_credentials"
        request.httpBody = Data(bodyString.utf8)

        let data: Data
        let response: HTTPURLResponse
        do {
            let (rawData, rawResponse) = try await transport.data(for: request)
            guard let http = rawResponse as? HTTPURLResponse else {
                throw IGDBError.networkError("Invalid HTTP response.")
            }
            data = rawData
            response = http
        } catch let error as IGDBError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            throw IGDBError.networkError(error.localizedDescription)
        }

        if response.statusCode == 400 || response.statusCode == 401 || response.statusCode == 403 {
            throw IGDBError.invalidCredentials
        }
        guard (200...299).contains(response.statusCode) else {
            throw IGDBError.httpError(statusCode: response.statusCode, message: extractErrorMessage(from: data))
        }

        do {
            let decoded = try JSONDecoder().decode(TwitchTokenResponse.self, from: data)
            let expiresAt = now().addingTimeInterval(max(0, decoded.expiresIn))
            return IGDBAccessToken(accessToken: decoded.accessToken, expiresAt: expiresAt)
        } catch {
            throw IGDBError.decodingError(error.localizedDescription)
        }
    }

    private func sendRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, rawResponse) = try await transport.data(for: request)
            guard let http = rawResponse as? HTTPURLResponse else {
                throw IGDBError.networkError("Invalid HTTP response.")
            }
            return (data, http)
        } catch let error as IGDBError {
            throw error
        } catch let error as CancellationError {
            throw error
        } catch {
            throw IGDBError.networkError(error.localizedDescription)
        }
    }

    private static func formURLEncode(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let message = json["message"] as? String {
                return message
            }
            if let title = json["title"] as? String {
                return title
            }
        }
        if let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
           let first = array.first,
           let title = first["title"] as? String {
            return title
        }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(160))
    }
}
