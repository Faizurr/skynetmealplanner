import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Settings for a Reddit "installed app" (public client, no secret).
public struct RedditOAuthConfig: Sendable {
    public let clientID: String
    public let redirectURI: String
    public let scopes: [String]
    public let userAgent: String

    public init(clientID: String, redirectURI: String, scopes: [String], userAgent: String) {
        self.clientID = clientID
        self.redirectURI = redirectURI
        self.scopes = scopes
        self.userAgent = userAgent
    }

    /// The URL scheme part of the redirect URI, used to catch the OAuth callback.
    public var callbackScheme: String {
        URLComponents(string: redirectURI)?.scheme ?? ""
    }
}

public struct Credentials: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date

    public init(accessToken: String, refreshToken: String?, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    public func isExpired(at now: Date = Date(), leeway: TimeInterval = 60) -> Bool {
        now.addingTimeInterval(leeway) >= expiresAt
    }
}

public enum OAuthError: Error, Equatable, Sendable {
    case denied(String)
    case stateMismatch
    case missingCode
    case invalidTokenResponse(String?)
}

public enum RedditOAuth {
    static let authorizeEndpoint = URL(string: "https://www.reddit.com/api/v1/authorize.compact")!
    static let tokenEndpoint = URL(string: "https://www.reddit.com/api/v1/access_token")!
    static let revokeEndpoint = URL(string: "https://www.reddit.com/api/v1/revoke_token")!

    /// The mobile-friendly consent page. `duration=permanent` gets a refresh token so the
    /// user signs in once; the app's own PIN guards every launch after that.
    public static func authorizeURL(config: RedditOAuthConfig, state: String) -> URL {
        var components = URLComponents(url: authorizeEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "duration", value: "permanent"),
            URLQueryItem(name: "scope", value: config.scopes.joined(separator: " ")),
        ]
        return components.url!
    }

    public static func authorizationCode(from callback: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }

        if let error = value("error") { throw OAuthError.denied(error) }
        guard value("state") == expectedState else { throw OAuthError.stateMismatch }
        guard var code = value("code"), !code.isEmpty else { throw OAuthError.missingCode }
        // Reddit sometimes appends a stray fragment marker to the code.
        if code.hasSuffix("#_") { code.removeLast(2) }
        return code
    }

    public static func tokenRequest(code: String, config: RedditOAuthConfig) -> URLRequest {
        formRequest(tokenEndpoint, config: config, fields: [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", config.redirectURI),
        ])
    }

    public static func refreshRequest(refreshToken: String, config: RedditOAuthConfig) -> URLRequest {
        formRequest(tokenEndpoint, config: config, fields: [
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
        ])
    }

    /// Revoking the refresh token also invalidates every access token issued from it.
    public static func revokeRequest(token: String, hint: String, config: RedditOAuthConfig) -> URLRequest {
        formRequest(revokeEndpoint, config: config, fields: [
            ("token", token),
            ("token_type_hint", hint),
        ])
    }

    public static func credentials(
        from data: Data,
        previousRefreshToken: String? = nil,
        now: Date = Date()
    ) throws -> Credentials {
        struct TokenResponse: Decodable {
            let accessToken: String?
            let refreshToken: String?
            let expiresIn: Double?
            let error: String?
        }
        let response = try RedditParser.decoder().decode(TokenResponse.self, from: data)
        guard let access = response.accessToken, !access.isEmpty else {
            throw OAuthError.invalidTokenResponse(response.error)
        }
        return Credentials(
            accessToken: access,
            refreshToken: response.refreshToken ?? previousRefreshToken,
            expiresAt: now.addingTimeInterval(response.expiresIn ?? 3600)
        )
    }

    /// 32 random bytes, URL-safe.
    public static func randomState() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: - Private

    private static func formRequest(_ url: URL, config: RedditOAuthConfig, fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let basic = Data("\(config.clientID):".utf8).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(config.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(fields.map { "\(formEncode($0))=\(formEncode($1))" }.joined(separator: "&").utf8)
        return request
    }

    static func formEncode(_ string: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }
}
