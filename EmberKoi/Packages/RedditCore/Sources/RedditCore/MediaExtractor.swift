import Foundation

/// Turns a Reddit post into a playable, silent MP4 clip — or `nil` if it isn't a video/GIF.
///
/// Preference order:
/// 1. Reddit-hosted video (`v.redd.it` DASH fallback MP4: video-only, so it is silent by construction)
/// 2. The same, from the original post of a crosspost
/// 3. Reddit's MP4 transcode of external clips (`reddit_video_preview`)
/// 4. Reddit's MP4 variant of an uploaded GIF
/// 5. Direct `.mp4` links and Imgur `.gifv`
public struct MediaExtractor: Sendable {
    /// Highest DASH rendition to request. 720p is true HD on a watch panel and decodes
    /// smoothly; `nil` streams whatever Reddit's fallback offers (often 1080p).
    public var maxVideoHeight: Int?

    /// Reddit's standard DASH ladder.
    static let dashLadder = [1080, 720, 480, 360, 270, 240, 220]

    public init(maxVideoHeight: Int? = 720) {
        self.maxVideoHeight = maxVideoHeight
    }

    func extract(_ post: RawPost) -> MediaItem? {
        if post.isSelf == true { return nil }
        let nsfw = post.over18 ?? false
        let poster = Self.posterURL(from: post.preview)

        if let video = post.secureMedia?.redditVideo ?? post.media?.redditVideo,
           let item = makeItem(id: post.name, video: video, poster: poster, nsfw: nsfw) {
            return item
        }

        for parent in post.crosspostParentList ?? [] {
            if let inner = extract(parent) {
                return MediaItem(
                    id: post.name,
                    videoURL: inner.videoURL,
                    posterURL: inner.posterURL ?? poster,
                    width: inner.width,
                    height: inner.height,
                    kind: inner.kind,
                    isNSFW: nsfw || inner.isNSFW
                )
            }
        }

        if let preview = post.preview?.redditVideoPreview,
           let item = makeItem(id: post.name, video: preview, poster: poster, nsfw: nsfw) {
            return item
        }

        if let mp4 = post.preview?.images?.first?.variants?.mp4?.source,
           let url = Self.secureURL(mp4.url) {
            return MediaItem(
                id: post.name, videoURL: url, posterURL: poster,
                width: mp4.width, height: mp4.height, kind: .gif, isNSFW: nsfw
            )
        }

        if let link = post.urlOverriddenByDest ?? post.url,
           let url = Self.directClipURL(link) {
            let source = post.preview?.images?.first?.source
            return MediaItem(
                id: post.name, videoURL: url, posterURL: poster,
                width: source?.width, height: source?.height, kind: .gif, isNSFW: nsfw
            )
        }

        return nil
    }

    private func makeItem(id: String, video: RawRedditVideo, poster: URL?, nsfw: Bool) -> MediaItem? {
        guard let raw = video.fallbackUrl, let url = Self.secureURL(raw) else { return nil }
        return MediaItem(
            id: id,
            videoURL: Self.capped(url, maxHeight: maxVideoHeight),
            posterURL: poster,
            width: video.width,
            height: video.height,
            kind: video.isGif == true ? .gif : .video,
            isNSFW: nsfw
        )
    }

    // MARK: - Helpers

    /// Rewrites `DASH_1080.mp4` → `DASH_720.mp4` (etc.) when above `maxHeight`.
    /// Reddit always encodes the full ladder below the source rendition, so lower rungs exist.
    static func capped(_ url: URL, maxHeight: Int?) -> URL {
        guard let maxHeight else { return url }
        let string = url.absoluteString
        guard let range = string.range(of: #"DASH_[0-9]+\.mp4"#, options: .regularExpression) else {
            return url
        }
        let digits = string[range].dropFirst("DASH_".count).dropLast(".mp4".count)
        guard let current = Int(digits), current > maxHeight,
              let target = dashLadder.first(where: { $0 <= maxHeight })
        else { return url }
        let rewritten = string.replacingCharacters(in: range, with: "DASH_\(target).mp4")
        return URL(string: rewritten) ?? url
    }

    /// Picks a poster around 320px wide: sharp on a watch, cheap to download.
    static func posterURL(from preview: RawPreview?) -> URL? {
        guard let image = preview?.images?.first else { return nil }
        let resolutions = image.resolutions ?? []
        let pick = resolutions.first(where: { ($0.width ?? 0) >= 320 }) ?? resolutions.last ?? image.source
        return pick.flatMap { secureURL($0.url) }
    }

    /// Direct MP4 links and Imgur GIFs (served as MP4). Anything else is not playable.
    static func directClipURL(_ link: String) -> URL? {
        guard let url = secureURL(link), let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        if host.hasSuffix("imgur.com"), path.hasSuffix(".gifv") || path.hasSuffix(".gif") {
            guard host.hasPrefix("i.") else { return nil }
            let base = url.deletingPathExtension().appendingPathExtension("mp4")
            var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
            components?.query = nil
            return components?.url
        }
        if path.hasSuffix(".mp4") { return url }
        return nil
    }

    /// Accepts only http(s), upgraded to https (App Transport Security).
    static func secureURL(_ string: String) -> URL? {
        guard var components = URLComponents(string: string),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              components.host?.isEmpty == false
        else { return nil }
        components.scheme = "https"
        return components.url
    }
}
