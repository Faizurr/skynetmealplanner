import Foundation

// Minimal, lenient mirrors of Reddit's JSON. Only the fields the extractor needs are decoded,
// and everything is optional: Reddit's payloads vary a lot between post types.
// Decoded with `.convertFromSnakeCase`.

struct Listing<Child: Decodable>: Decodable {
    struct Body: Decodable {
        let after: String?
        let children: [Lossy<Thing<Child>>]
    }
    let data: Body
}

struct Thing<Payload: Decodable>: Decodable {
    let kind: String?
    let data: Payload
}

/// Decodes `T` or swallows the error, so one odd post never sinks a whole page.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: any Decoder) throws {
        value = try? T(from: decoder)
    }
}

struct RawPost: Decodable {
    let name: String
    let url: String?
    let urlOverriddenByDest: String?
    let isVideo: Bool?
    let isSelf: Bool?
    let over18: Bool?
    let media: RawMedia?
    let secureMedia: RawMedia?
    let preview: RawPreview?
    let crosspostParentList: [RawPost]?
}

struct RawMedia: Decodable {
    let redditVideo: RawRedditVideo?
}

struct RawRedditVideo: Decodable {
    let fallbackUrl: String?
    let hlsUrl: String?
    let width: Int?
    let height: Int?
    let isGif: Bool?
}

struct RawPreview: Decodable {
    let images: [RawPreviewImage]?
    let redditVideoPreview: RawRedditVideo?
}

struct RawPreviewImage: Decodable {
    let source: RawImage?
    let resolutions: [RawImage]?
    let variants: RawVariants?
}

struct RawVariants: Decodable {
    let mp4: RawVariantImage?
}

struct RawVariantImage: Decodable {
    let source: RawImage?
}

struct RawImage: Decodable {
    let url: String
    let width: Int?
    let height: Int?
}

struct RawSubreddit: Decodable {
    let displayName: String
    let communityIcon: String?
    let iconImg: String?
    let over18: Bool?
}
