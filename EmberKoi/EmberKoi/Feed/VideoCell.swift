import AVKit
import RedditCore
import SwiftUI

/// One full-bleed clip. No title, no score, no chrome — just the picture.
///
/// The poster shows instantly (small JPEG) and cross-fades into video on the first frame.
/// Tall clips fill the face; wide clips are fitted over a blurred copy of their own poster.
struct VideoCell: View {
    let item: MediaItem
    let entry: PlaybackEntry?

    var body: some View {
        let fill = item.prefersFill
        let aspect = item.aspectRatio ?? 9.0 / 16.0

        Color.black
            .overlay {
                if let poster = item.posterURL {
                    AsyncImage(url: poster, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                        if let image = phase.image {
                            ZStack {
                                if !fill {
                                    image.resizable().scaledToFill()
                                        .blur(radius: 16)
                                        .opacity(0.45)
                                }
                                image.resizable().aspectRatio(contentMode: fill ? .fill : .fit)
                            }
                        }
                    }
                }
            }
            .overlay {
                if let entry {
                    // VideoPlayer never receives touches or focus: no controls, no crown volume.
                    VideoPlayer(player: entry.player)
                        .aspectRatio(aspect, contentMode: fill ? .fill : .fit)
                        .opacity(entry.isReady ? 1 : 0)
                        .animation(.easeOut(duration: 0.25), value: entry.isReady)
                        .allowsHitTesting(false)
                        .disabled(true)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                if entry?.isReady != true {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white.opacity(0.7))
                        .padding(.bottom, 10)
                        .transition(.opacity)
                }
            }
            .clipped()
            .accessibilityElement()
            .accessibilityLabel(item.kind == .gif ? "GIF" : "Video")
    }
}
