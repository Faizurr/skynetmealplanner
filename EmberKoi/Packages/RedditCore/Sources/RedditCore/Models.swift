import Foundation

/// What kind of clip a post resolved to. Both are played as silent, looping MP4.
public enum MediaKind: String, Sendable, Codable {
    case video
    case gif
}

/// A single playable clip. Deliberately tiny: the feed shows no titles, scores or authors.
public struct MediaItem: Sendable, Hashable, Identifiable, Codable {
    /// Reddit fullname of the post (`t3_xxxxx`).
    public let id: String
    public let videoURL: URL
    public let posterURL: URL?
    public let width: Int?
    public let height: Int?
    public let kind: MediaKind
    public let isNSFW: Bool

    public init(
        id: String,
        videoURL: URL,
        posterURL: URL?,
        width: Int?,
        height: Int?,
        kind: MediaKind,
        isNSFW: Bool
    ) {
        self.id = id
        self.videoURL = videoURL
        self.posterURL = posterURL
        self.width = width
        self.height = height
        self.kind = kind
        self.isNSFW = isNSFW
    }

    /// width / height, when Reddit tells us.
    public var aspectRatio: Double? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return Double(width) / Double(height)
    }

    /// Portrait and square clips fill the watch face edge to edge; wide clips are fitted
    /// over a blurred backdrop so nothing important is cropped away.
    public var prefersFill: Bool { (aspectRatio ?? 9.0 / 16.0) <= 1.05 }
}

public struct FeedPage: Sendable {
    public let items: [MediaItem]
    /// Reddit pagination cursor; `nil` means the listing is exhausted.
    public let after: String?
    /// How many posts were looked at to find `items` (videos are a minority of posts).
    public let scannedCount: Int

    public init(items: [MediaItem], after: String?, scannedCount: Int) {
        self.items = items
        self.after = after
        self.scannedCount = scannedCount
    }
}

public struct Subreddit: Sendable, Hashable, Identifiable, Codable {
    public var id: String { name.lowercased() }
    public let name: String
    public let iconURL: URL?
    public let isNSFW: Bool

    public init(name: String, iconURL: URL?, isNSFW: Bool) {
        self.name = name
        self.iconURL = iconURL
        self.isNSFW = isNSFW
    }
}

/// Where the endless scroll pulls clips from.
public enum FeedSource: Sendable, Hashable, Codable {
    /// The account's personalised home feed (`/best`).
    case forYou
    /// Only communities the account subscribes to (`/hot` front page).
    case subscribed
    /// A single subscribed community.
    case subreddit(String)
    /// Reddit search, filtered down to playable clips.
    case search(String)

    public var title: String {
        switch self {
        case .forYou: "For You"
        case .subscribed: "Subscribed"
        case .subreddit(let name): "r/\(name)"
        case .search(let query): query
        }
    }
}
