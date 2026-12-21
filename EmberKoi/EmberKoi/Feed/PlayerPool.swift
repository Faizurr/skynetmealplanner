import AVFoundation
import Combine
import Observation
import RedditCore

/// Playback state for one clip.
@Observable
final class PlaybackEntry {
    let player: SilentPlayer
    /// True once the first frame is on screen; the poster cross-fades to video then.
    var isReady = false
    @ObservationIgnored fileprivate var subscriptions: Set<AnyCancellable> = []

    init(player: SilentPlayer) {
        self.player = player
    }
}

/// Keeps at most four players alive — previous, current and two ahead — so swipes are instant
/// while memory stays flat however long the scroll goes on. Only the current clip plays.
@Observable
final class PlayerPool {
    private(set) var entries: [String: PlaybackEntry] = [:]

    /// Called when a clip can't be played (bad URL, codec, or stalled) so the feed can skip it.
    @ObservationIgnored var onFailure: ((String) -> Void)?
    @ObservationIgnored private var currentID: String?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var watchdogID: String?

    private let stallTimeout: Duration = .seconds(15)

    func entry(for id: String) -> PlaybackEntry? { entries[id] }

    func sync(items: [MediaItem], index: Int, shouldPlay: Bool) {
        guard items.indices.contains(index) else { drain(); return }

        let window = items[max(0, index - 1)...min(items.count - 1, index + 2)]
        let keep = Set(window.map(\.id))
        for (id, entry) in entries where !keep.contains(id) {
            teardown(entry)
            entries[id] = nil
        }
        for item in window where entries[item.id] == nil {
            entries[item.id] = makeEntry(for: item)
        }

        let current = items[index].id
        if let previous = currentID, previous != current {
            // Scrolling back to a clip starts it from the top, like any vertical video feed.
            entries[previous]?.player.seek(to: .zero)
        }
        currentID = current

        for (id, entry) in entries {
            if id == current, shouldPlay {
                if entry.player.timeControlStatus == .paused { entry.player.play() }
            } else {
                entry.player.pause()
            }
        }

        if shouldPlay, entries[current]?.isReady == false {
            armWatchdog(for: current)
        } else {
            cancelWatchdog()
        }
    }

    func pauseAll() {
        cancelWatchdog()
        entries.values.forEach { $0.player.pause() }
    }

    /// Releases every player (used on lock, source change and sign out).
    func drain() {
        cancelWatchdog()
        entries.values.forEach(teardown)
        entries = [:]
        currentID = nil
    }

    // MARK: Private

    private func makeEntry(for item: MediaItem) -> PlaybackEntry {
        let player = SilentPlayer()
        let playerItem = AVPlayerItem(url: item.videoURL)
        playerItem.preferredForwardBufferDuration = 4   // enough for smooth starts, light on data
        player.replaceCurrentItem(with: playerItem)

        let entry = PlaybackEntry(player: player)
        let id = item.id

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak entry] status in
                if status == .playing { entry?.isReady = true }
            }
            .store(in: &entry.subscriptions)

        playerItem.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                if status == .failed { self?.onFailure?(id) }
            }
            .store(in: &entry.subscriptions)

        // Seamless loop: with `actionAtItemEnd = .none` the rate stays 1, so a seek restarts it.
        NotificationCenter.default
            .publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: playerItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak player] _ in player?.seek(to: .zero) }
            .store(in: &entry.subscriptions)

        return entry
    }

    private func teardown(_ entry: PlaybackEntry) {
        entry.subscriptions.removeAll()
        entry.player.pause()
        entry.player.replaceCurrentItem(with: nil)
    }

    private func armWatchdog(for id: String) {
        guard watchdogID != id else { return }
        watchdog?.cancel()
        watchdogID = id
        let timeout = stallTimeout
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, self.currentID == id,
                  self.entries[id]?.isReady == false else { return }
            self.watchdogID = nil
            self.onFailure?(id)
        }
    }

    private func cancelWatchdog() {
        watchdog?.cancel()
        watchdog = nil
        watchdogID = nil
    }
}
