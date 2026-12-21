import Foundation
import RedditCore

nonisolated enum AppConfig {
    /// Display name, rolled at random by `Scripts/reroll.sh`.
    static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "EmberKoi"
    }

    /// Reddit OAuth settings from Info.plist (filled from `Config/App.xcconfig`).
    /// `nil` until a client ID has been configured.
    static var reddit: RedditOAuthConfig? {
        let info = Bundle.main.infoDictionary ?? [:]
        let clientID = (info["RedditClientID"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !clientID.isEmpty, !clientID.hasPrefix("$("), clientID != "YOUR_CLIENT_ID" else { return nil }
        let scheme = info["RedditRedirectScheme"] as? String ?? "emberkoi"
        let version = info["CFBundleShortVersionString"] as? String ?? "1.0"
        let bundleID = Bundle.main.bundleIdentifier ?? "app.emberkoi"
        return RedditOAuthConfig(
            clientID: clientID,
            redirectURI: "\(scheme)://oauth",
            scopes: ["read", "mysubreddits"],   // least privilege: read feeds + list subscriptions
            userAgent: "watchos:\(bundleID):\(version) (standalone watch client)"
        )
    }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForRequest = 20
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.urlCache = .shared
        return URLSession(configuration: configuration)
    }()

    static func configureCaches() {
        URLCache.shared = URLCache(memoryCapacity: 8 << 20, diskCapacity: 48 << 20, directory: nil)
    }
}
