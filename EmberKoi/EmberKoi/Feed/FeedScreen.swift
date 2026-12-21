import SwiftUI

/// Video surface + the right-hand pane that slides over it.
struct FeedScreen: View {
    @Environment(AppModel.self) private var model
    @State private var isPaneOpen = false
    @State private var paneDrag: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let reveal = paneReveal(width: width)

            ZStack {
                FeedPager(
                    feed: model.feed,
                    isInteractive: !isPaneOpen,
                    onHorizontalDrag: { dx in paneDrag = min(0, dx) },
                    onHorizontalEnd: { dx, predicted in
                        settlePane(open: dx < -width * 0.25 || predicted < -width * 0.6)
                    }
                )
                .scaleEffect(1 - 0.06 * reveal)
                .brightness(-0.3 * reveal)

                SourcePane(
                    feed: model.feed,
                    onClose: { settlePane(open: false) },
                    onSignOut: { model.signOut() }
                )
                .frame(width: width)
                .offset(x: width * (1 - reveal))
                .opacity(reveal > 0.001 ? 1 : 0)
                .allowsHitTesting(isPaneOpen)
                .simultaneousGesture(closeGesture(width: width), including: isPaneOpen ? .all : .none)
            }
        }
        .ignoresSafeArea()
        .persistentSystemOverlays(.hidden)
    }

    /// 0 = closed, 1 = fully open, tracking the finger in between.
    private func paneReveal(width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let base: CGFloat = isPaneOpen ? 1 : 0
        return min(1, max(0, base - paneDrag / width))
    }

    private func settlePane(open: Bool) {
        withAnimation(Theme.snappy) {
            isPaneOpen = open
            paneDrag = 0
        }
    }

    private func closeGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                let dx = value.translation.width
                if dx > 0, dx > abs(value.translation.height) { paneDrag = dx }
            }
            .onEnded { value in
                let dx = value.translation.width
                let horizontal = abs(dx) > abs(value.translation.height)
                settlePane(open: !(horizontal && (dx > width * 0.3 || value.predictedEndTranslation.width > width * 0.6)))
            }
    }
}
