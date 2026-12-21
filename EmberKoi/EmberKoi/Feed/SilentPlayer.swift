import AVFoundation

/// An `AVPlayer` that cannot make a sound. Mute and volume are pinned in the setters,
/// so no code path — ours, AVKit's, or a system control — can ever turn audio on.
///
/// (Reddit's DASH fallback streams carry no audio track at all; this is the belt to those braces.)
nonisolated final class SilentPlayer: AVPlayer, @unchecked Sendable {
    override init() {
        super.init()
        super.isMuted = true
        super.volume = 0
        actionAtItemEnd = .none
        automaticallyWaitsToMinimizeStalling = true
    }

    override var isMuted: Bool {
        get { true }
        set { super.isMuted = true }
    }

    override var volume: Float {
        get { 0 }
        set { super.volume = 0 }
    }
}
