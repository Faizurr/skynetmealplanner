import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum RedditError: Error, Equatable, Sendable {
    /// The session is gone (refresh token revoked or expired). The app should sign out.
    case signedOut
    case forbidden
    case notFound
    case rateLimited(retryAfter: TimeInterval?)
    case http(Int)
    case invalidResponse
}

extension FeedSource {
    func request(after: String?, limit: Int, hideNSFW: Bool) -> (path: String, query: [URLQueryItem]) {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let after { query.append(URLQueryItem(name: "after", value: after)) }
        switch self {
        case .forYou:
            return ("/best", query)
        case .subscribed:
            return ("/hot", query)
        case .subreddit(let name):
            return ("/r/\(FeedSource.sanitized(name))/hot", query)
        case .search(let text):
            query += [
                URLQueryItem(name: "q", value: text),
                URLQueryItem(name: "type", value: "link"),
                URLQueryItem(name: "sort", value: "relevance"),
                URLQueryItem(name: "t", value: "all"),
                URLQueryItem(name: "include_over_18", value: hideNSFW ? "off" : "on"),
            ]
            return ("/search", query)
        }
    }

    /// Subreddit names are `[A-Za-z0-9_]`; strip anything else so it can't alter the path.
    static func sanitized(_ name: String) -> String {
        String(name.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "_" })
    }
}

/// Thread-safe Reddit API client with transparent, coalesced token refresh.
public actor RedditClient {
    public typealias CredentialsObserver = @Sendable (Credentials?) async -> Void

    private let config: RedditOAuthConfig
    private let session: URLSession
    private let extractor: MediaExtractor
    private let onCredentialsChange: CredentialsObserver
    private var credentials: Credentials?
    private var refreshTask: Task<Credentials, any Error>?

    public init(
        config: RedditOAuthConfig,
        credentials: Credentials,
        session: URLSession,
        extractor: MediaExtractor = MediaExtractor(),
        onCredentialsChange: @escaping CredentialsObserver
    ) {
        self.config = config
        self.credentials = credentials
        self.session = session
        self.extractor = extractor
        self.onCredentialsChange = onCredentialsChange
    }

    // MARK: - Sign in / out

    public static func exchange(code: String, config: RedditOAuthConfig, session: URLSession) async throws -> Credentials {
        let (data, response) = try await session.data(for: RedditOAuth.tokenRequest(code: code, config: config))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OAuthError.invalidTokenResponse("HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        return try RedditOAuth.credentials(from: data)
    }

    /// Best effort: tells Reddit to kill the refresh token (and every access token from it).
    public func revoke() async {
        guard let current = credentials else { return }
        credentials = nil
        let (token, hint) = current.refreshToken.map { ($0, "refresh_token") } ?? (current.accessToken, "access_token")
        _ = try? await session.data(for: RedditOAuth.revokeRequest(token: token, hint: hint, config: config))
    }

    // MARK: - Content

    /// Fetches clips for `source`, walking pages until at least `minimumCount` playable clips
    /// are found (most posts are not videos) or `maxPages` requests were made.
    public func media(
        for source: FeedSource,
        after: String?,
        hideNSFW: Bool,
        minimumCount: Int = 8,
        maxPages: Int = 4
    ) async throws -> FeedPage {
        var cursor = after
        var collected: [MediaItem] = []
        var scanned = 0
        for _ in 0..<maxPages {
            try Task.checkCancellation()
            let request = source.request(after: cursor, limit: 100, hideNSFW: hideNSFW)
            let data = try await get(request.path, query: request.query)
            let page = try RedditParser.feedPage(from: data, extractor: extractor)
            scanned += page.scannedCount
            collected += hideNSFW ? page.items.filter { !$0.isNSFW } : page.items
            cursor = page.after
            if cursor == nil || collected.count >= minimumCount { break }
        }
        return FeedPage(items: collected, after: cursor, scannedCount: scanned)
    }

    public func subscriptions(maxPages: Int = 5) async throws -> [Subreddit] {
        var all: [Subreddit] = []
        var cursor: String?
        for _ in 0..<maxPages {
            var query = [URLQueryItem(name: "limit", value: "100")]
            if let cursor { query.append(URLQueryItem(name: "after", value: cursor)) }
            let data = try await get("/subreddits/mine/subscriber", query: query)
            let page = try RedditParser.subreddits(from: data)
            all += page.items
            cursor = page.after
            if cursor == nil { break }
        }
        return all.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Transport

    private func get(_ path: String, query: [URLQueryItem]) async throws -> Data {
        var retriedAuth = false
        while true {
            let token = try await validAccessToken()
            var components = URLComponents()
            components.scheme = "https"
            components.host = "oauth.reddit.com"
            components.path = path
            components.queryItems = query + [URLQueryItem(name: "raw_json", value: "1")]
            guard let url = components.url else { throw RedditError.invalidResponse }

            var request = URLRequest(url: url)
            request.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(config.userAgent, forHTTPHeaderField: "User-Agent")

            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw RedditError.invalidResponse }
            switch http.statusCode {
            case 200..<300:
                return data
            case 401 where !retriedAuth:
                retriedAuth = true
                _ = try await refresh()
            case 401:
                throw RedditError.signedOut
            case 403:
                throw RedditError.forbidden
            case 404:
                throw RedditError.notFound
            case 429:
                let retry = (http.value(forHTTPHeaderField: "Retry-After")
                    ?? http.value(forHTTPHeaderField: "x-ratelimit-reset")).flatMap(TimeInterval.init)
                throw RedditError.rateLimited(retryAfter: retry)
            default:
                throw RedditError.http(http.statusCode)
            }
        }
    }

    private func validAccessToken() async throws -> String {
        guard let current = credentials else { throw RedditError.signedOut }
        if !current.isExpired() { return current.accessToken }
        return try await refresh().accessToken
    }

    /// Concurrent callers share a single in-flight refresh.
    private func refresh() async throws -> Credentials {
        if let refreshTask { return try await refreshTask.value }
        guard let refreshToken = credentials?.refreshToken else { throw RedditError.signedOut }

        let config = config, session = session
        let task = Task { try await Self.performRefresh(refreshToken: refreshToken, config: config, session: session) }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let fresh = try await task.value
            credentials = fresh
            await onCredentialsChange(fresh)
            return fresh
        } catch RedditError.signedOut {
            credentials = nil
            await onCredentialsChange(nil)
            throw RedditError.signedOut
        }
    }

    private static func performRefresh(refreshToken: String, config: RedditOAuthConfig, session: URLSession) async throws -> Credentials {
        let (data, response) = try await session.data(for: RedditOAuth.refreshRequest(refreshToken: refreshToken, config: config))
        guard let http = response as? HTTPURLResponse else { throw RedditError.invalidResponse }
        switch http.statusCode {
        case 200..<300:
            do {
                return try RedditOAuth.credentials(from: data, previousRefreshToken: refreshToken)
            } catch OAuthError.invalidTokenResponse {
                throw RedditError.signedOut   // e.g. {"error": "invalid_grant"}
            }
        case 400, 401, 403:
            throw RedditError.signedOut
        case 429:
            throw RedditError.rateLimited(retryAfter: nil)
        default:
            throw RedditError.http(http.statusCode)
        }
    }
}
