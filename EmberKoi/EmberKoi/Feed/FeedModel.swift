import Foundation
import Observation
import RedditCore

/// The endless clip queue for the selected source, plus the things the side pane edits.
@Observable
final class FeedModel {
    private(set) var items: [MediaItem] = []
    private(set) var source: FeedSource
    private(set) var isLoading = false
    private(set) var reachedEnd = false
    private(set) var loadFailed = false
    private(set) var subscriptions: [Subreddit] = []
    private(set) var isLoadingSubscriptions = false
    private(set) var recentSearches: [String]
    private(set) var isUserPaused = false

    var index = 0 {
        didSet {
            guard index != oldValue else { return }
            isUserPaused = false
            syncPlayback()
            loadMoreIfNeeded()
        }
    }

    var hideNSFW: Bool {
        didSet {
            guard hideNSFW != oldValue else { return }
            defaults.set(hideNSFW, forKey: Keys.hideNSFW)
            reload()
        }
    }

    let pool = PlayerPool()
    @ObservationIgnored var onSessionExpired: (() -> Void)?

    @ObservationIgnored private var client: RedditClient?
    @ObservationIgnored private var after: String?
    @ObservationIgnored private var seen = Set<String>()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var isSuspended = true
    @ObservationIgnored private var isLocked = true
    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Keys {
        static let source = "feed.source"
        static let hideNSFW = "feed.hideNSFW"
        static let recents = "feed.recentSearches"
    }

    init() {
        let defaults = UserDefaults.standard
        source = defaults.data(forKey: Keys.source)
            .flatMap { try? JSONDecoder().decode(FeedSource.self, from: $0) } ?? .forYou
        hideNSFW = defaults.object(forKey: Keys.hideNSFW) as? Bool ?? true
        recentSearches = defaults.stringArray(forKey: Keys.recents) ?? []
        pool.onFailure = { [weak self] id in self?.drop(id) }
    }

    var current: MediaItem? { items.indices.contains(index) ? items[index] : nil }

    var visibleSubscriptions: [Subreddit] {
        hideNSFW ? subscriptions.filter { !$0.isNSFW } : subscriptions
    }

    // MARK: Session

    func attach(_ client: RedditClient) {
        let isNewSession = self.client == nil
        self.client = client
        isSuspended = false
        isLocked = false
        if isNewSession || items.isEmpty {
            reload()
            loadSubscriptions()
        } else {
            syncPlayback()   // resuming after the PIN: rebuild players at the same spot
        }
    }

    func suspendForLock() {
        isLocked = true
        pool.drain()
    }

    func detach() {
        loadTask?.cancel()
        generation += 1
        client = nil
        isLocked = true
        isLoading = false
        isUserPaused = false
        items = []
        subscriptions = []
        seen = []
        after = nil
        index = 0
        pool.drain()
    }

    func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended, client != nil else { return }
        isSuspended = suspended
        if suspended { pool.pauseAll() } else { syncPlayback() }
    }

    static func clearPersistedState() {
        let defaults = UserDefaults.standard
        [Keys.source, Keys.hideNSFW, Keys.recents].forEach(defaults.removeObject(forKey:))
    }

    // MARK: Interaction

    func select(_ newSource: FeedSource) {
        if case .search(let query) = newSource { remember(query) }
        guard newSource != source || items.isEmpty else { return }
        source = newSource
        if let data = try? JSONEncoder().encode(newSource) { defaults.set(data, forKey: Keys.source) }
        reload()
    }

    func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        select(.search(query))
    }

    func togglePause() {
        isUserPaused.toggle()
        syncPlayback()
    }

    func retry() {
        loadFailed = false
        if items.isEmpty { reload() } else { loadMore() }
    }

    // MARK: Loading

    func reload() {
        loadTask?.cancel()
        generation += 1
        isLoading = false
        reachedEnd = false
        loadFailed = false
        after = nil
        seen = []
        pool.drain()
        items = []
        index = 0
        loadMore()
    }

    private func loadMoreIfNeeded() {
        if index >= items.count - 4 { loadMore() }
    }

    private func loadMore() {
        guard let client, !isLoading, !reachedEnd else { return }
        isLoading = true
        let generation = generation, source = source, after = after, hideNSFW = hideNSFW

        loadTask = Task { [weak self] in
            do {
                let page = try await client.media(for: source, after: after, hideNSFW: hideNSFW)
                guard let self, generation == self.generation else { return }
                self.append(page)
            } catch is CancellationError {
                return
            } catch RedditError.signedOut {
                self?.onSessionExpired?()
                return
            } catch {
                guard let self, generation == self.generation else { return }
                self.loadFailed = true
            }
            guard let self, generation == self.generation else { return }
            self.isLoading = false
            // The first pages of a sparse source can be all text; keep digging quietly.
            if !self.loadFailed, !self.reachedEnd, self.items.count - self.index < 4 { self.loadMore() }
        }
    }

    private func append(_ page: FeedPage) {
        let fresh = page.items.filter { seen.insert($0.id).inserted }
        let wasEmpty = items.isEmpty
        items.append(contentsOf: fresh)
        after = page.after
        reachedEnd = page.after == nil
        if wasEmpty || items.count - index <= 3 { syncPlayback() }
    }

    private func loadSubscriptions() {
        guard let client else { return }
        isLoadingSubscriptions = true
        Task { [weak self] in
            let subs = (try? await client.subscriptions()) ?? []
            guard let self else { return }
            self.subscriptions = subs
            self.isLoadingSubscriptions = false
        }
    }

    // MARK: Playback

    private func syncPlayback() {
        guard !isLocked else { return }   // nothing plays (or even buffers) behind the PIN screen
        pool.sync(items: items, index: index, shouldPlay: !isSuspended && !isUserPaused)
    }

    /// Unplayable clips silently vanish from the queue; the next one slides into place.
    private func drop(_ id: String) {
        guard let position = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: position)
        if position < index {
            index -= 1
        } else if index >= items.count, !items.isEmpty {
            index = items.count - 1
        } else {
            syncPlayback()
            loadMoreIfNeeded()
        }
    }

    private func remember(_ query: String) {
        var recents = recentSearches.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        recents.insert(query, at: 0)
        recentSearches = Array(recents.prefix(5))
        defaults.set(recentSearches, forKey: Keys.recents)
    }
}
