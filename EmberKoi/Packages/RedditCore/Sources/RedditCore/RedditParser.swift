import Foundation

public enum RedditParser {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    /// Parses a link listing and keeps only playable clips, de-duplicated by post.
    public static func feedPage(from data: Data, extractor: MediaExtractor = MediaExtractor()) throws -> FeedPage {
        let listing = try decoder().decode(Listing<RawPost>.self, from: data)
        var seen = Set<String>()
        var items: [MediaItem] = []
        for child in listing.data.children {
            guard let post = child.value?.data,
                  let item = extractor.extract(post),
                  seen.insert(item.id).inserted
            else { continue }
            items.append(item)
        }
        return FeedPage(items: items, after: listing.data.after, scannedCount: listing.data.children.count)
    }

    public static func subreddits(from data: Data) throws -> (items: [Subreddit], after: String?) {
        let listing = try decoder().decode(Listing<RawSubreddit>.self, from: data)
        let items = listing.data.children.compactMap { child -> Subreddit? in
            guard let raw = child.value?.data else { return nil }
            let icon = [raw.communityIcon, raw.iconImg]
                .compactMap { $0 }
                .first(where: { !$0.isEmpty })
                .flatMap(MediaExtractor.secureURL)
            return Subreddit(name: raw.displayName, iconURL: icon, isNSFW: raw.over18 ?? false)
        }
        return (items, listing.data.after)
    }
}
