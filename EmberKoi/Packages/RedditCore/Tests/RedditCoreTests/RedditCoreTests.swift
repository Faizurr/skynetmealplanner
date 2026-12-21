import Foundation
import Testing
@testable import RedditCore

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite("Media extraction")
struct MediaExtractionTests {
    @Test func keepsOnlyPlayableClipsInOrder() throws {
        let page = try RedditParser.feedPage(from: fixture("listing"))
        #expect(page.items.map(\.id) == ["t3_video1", "t3_gif", "t3_imgur", "t3_xpost", "t3_external"])
        #expect(page.after == "t3_next")
        #expect(page.scannedCount == 9)
    }

    @Test func capsRedditVideoToHD() throws {
        let video = try #require(try RedditParser.feedPage(from: fixture("listing")).items.first)
        #expect(video.videoURL.absoluteString == "https://v.redd.it/abc123/DASH_720.mp4?source=fallback")
        #expect(video.kind == .video)
        #expect(video.prefersFill)
        #expect(video.posterURL?.absoluteString == "https://preview.redd.it/p1_320.jpg")
    }

    @Test func maxQualityKeepsSourceRendition() throws {
        let page = try RedditParser.feedPage(from: fixture("listing"), extractor: MediaExtractor(maxVideoHeight: nil))
        #expect(page.items.first?.videoURL.absoluteString.contains("DASH_1080") == true)
    }

    @Test func gifUsesMP4VariantAndKeepsNSFWFlag() throws {
        let gif = try #require(try RedditParser.feedPage(from: fixture("listing")).items.first { $0.id == "t3_gif" })
        #expect(gif.kind == .gif)
        #expect(gif.isNSFW)
        #expect(gif.videoURL.absoluteString == "https://preview.redd.it/funny.gif?format=mp4&s=sig")
        #expect(!gif.prefersFill)
    }

    @Test func imgurGifvBecomesSecureMP4() throws {
        let clip = try #require(try RedditParser.feedPage(from: fixture("listing")).items.first { $0.id == "t3_imgur" })
        #expect(clip.videoURL.absoluteString == "https://i.imgur.com/Zap.mp4")
    }

    @Test func crosspostResolvesParentButKeepsOuterID() throws {
        let clip = try #require(try RedditParser.feedPage(from: fixture("listing")).items.first { $0.id == "t3_xpost" })
        #expect(clip.videoURL.absoluteString == "https://v.redd.it/orig/DASH_480.mp4?source=fallback")
        #expect(clip.aspectRatio! > 1.7)
    }

    @Test(arguments: [
        ("https://v.redd.it/a/DASH_1080.mp4", 720, "https://v.redd.it/a/DASH_720.mp4"),
        ("https://v.redd.it/a/DASH_720.mp4", 720, "https://v.redd.it/a/DASH_720.mp4"),
        ("https://v.redd.it/a/DASH_1080.mp4", 480, "https://v.redd.it/a/DASH_480.mp4"),
        ("https://v.redd.it/a/DASH_2_4_M", 720, "https://v.redd.it/a/DASH_2_4_M"),
    ])
    func dashCapping(input: String, cap: Int, expected: String) {
        #expect(MediaExtractor.capped(URL(string: input)!, maxHeight: cap).absoluteString == expected)
    }

    @Test func rejectsNonWebSchemes() {
        #expect(MediaExtractor.secureURL("javascript:alert(1)") == nil)
        #expect(MediaExtractor.secureURL("file:///etc/passwd") == nil)
        #expect(MediaExtractor.secureURL("http://x.com/a.mp4")?.scheme == "https")
    }
}

@Suite("Subreddits")
struct SubredditTests {
    @Test func parsesIconsAndFlags() throws {
        let (items, after) = try RedditParser.subreddits(from: fixture("subreddits"))
        #expect(after == nil)
        #expect(items.map(\.name) == ["zebras", "Aww", "spicy"])
        #expect(items[0].iconURL?.host == "b.thumbs.redditmedia.com")
        #expect(items[1].iconURL?.absoluteString == "https://styles.redditmedia.com/aww.png?s=1")
        #expect(items[2].isNSFW && items[2].iconURL == nil)
    }

    @Test func sourcePathsAreSafe() {
        #expect(FeedSource.subreddit("aww/../../api").request(after: nil, limit: 10, hideNSFW: true).path == "/r/awwapi/hot")
        let search = FeedSource.search("cats").request(after: "t3_x", limit: 100, hideNSFW: true)
        #expect(search.path == "/search")
        #expect(search.query.contains(URLQueryItem(name: "include_over_18", value: "off")))
        #expect(search.query.contains(URLQueryItem(name: "after", value: "t3_x")))
    }
}

@Suite("OAuth")
struct OAuthTests {
    let config = RedditOAuthConfig(
        clientID: "abc", redirectURI: "emberkoi://oauth",
        scopes: ["read", "mysubreddits"], userAgent: "watchos:test:1.0"
    )

    @Test func authorizeURLHasRequiredParameters() throws {
        let url = RedditOAuth.authorizeURL(config: config, state: "s1")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let dict = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(dict["client_id"] == "abc")
        #expect(dict["duration"] == "permanent")
        #expect(dict["scope"] == "read mysubreddits")
        #expect(dict["redirect_uri"] == "emberkoi://oauth")
        #expect(config.callbackScheme == "emberkoi")
    }

    @Test func callbackParsing() throws {
        #expect(try RedditOAuth.authorizationCode(from: URL(string: "emberkoi://oauth?state=s1&code=xyz#_")!, expectedState: "s1") == "xyz")
        #expect(throws: OAuthError.stateMismatch) {
            try RedditOAuth.authorizationCode(from: URL(string: "emberkoi://oauth?state=evil&code=xyz")!, expectedState: "s1")
        }
        #expect(throws: OAuthError.denied("access_denied")) {
            try RedditOAuth.authorizationCode(from: URL(string: "emberkoi://oauth?state=s1&error=access_denied")!, expectedState: "s1")
        }
    }

    @Test func refreshKeepsPreviousRefreshToken() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let creds = try RedditOAuth.credentials(
            from: Data(#"{"access_token":"new","token_type":"bearer","expires_in":86400,"scope":"read"}"#.utf8),
            previousRefreshToken: "keep", now: now
        )
        #expect(creds == Credentials(accessToken: "new", refreshToken: "keep", expiresAt: now.addingTimeInterval(86400)))
        #expect(!creds.isExpired(at: now))
        #expect(creds.isExpired(at: now.addingTimeInterval(86400 - 30)))
    }

    @Test func errorBodyIsRejected() {
        #expect(throws: OAuthError.invalidTokenResponse("invalid_grant")) {
            try RedditOAuth.credentials(from: Data(#"{"error":"invalid_grant"}"#.utf8))
        }
    }

    @Test func tokenRequestIsBasicAuthFormPost() throws {
        let request = RedditOAuth.tokenRequest(code: "c+d", config: config)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic " + Data("abc:".utf8).base64EncodedString())
        let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
        #expect(body == "grant_type=authorization_code&code=c%2Bd&redirect_uri=emberkoi%3A%2F%2Foauth")
    }

    @Test func stateIsURLSafeAndUnique() {
        let a = RedditOAuth.randomState(), b = RedditOAuth.randomState()
        #expect(a != b && a.count >= 40)
        #expect(a.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    }
}
