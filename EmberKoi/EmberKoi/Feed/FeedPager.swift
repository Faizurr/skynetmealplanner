import RedditCore
import SwiftUI

/// The doom-scroll surface.
///
/// * Swipe up / down, or turn the Digital Crown one detent → next / previous clip.
/// * Double-tap gesture (pinch, Series 9+ / Ultra 2+) → next clip.
/// * Tap → pause / resume.
/// * Swipe left → the side pane (handled by the parent via `onHorizontalDrag`/`onHorizontalEnd`).
///
/// Only the previous, current and next cells exist in the view tree, so the cost is flat
/// no matter how deep the scroll goes.
struct FeedPager: View {
    @Bindable var feed: FeedModel
    /// False while the side pane is open: gestures and the crown belong to the pane then.
    var isInteractive: Bool
    var onHorizontalDrag: (CGFloat) -> Void
    var onHorizontalEnd: (_ translation: CGFloat, _ predicted: CGFloat) -> Void

    @State private var dragY: CGFloat = 0
    @State private var axis: Axis?
    @State private var crown: Double = 0
    @State private var swipeCount = 0
    @FocusState private var crownFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack {
                Color.black

                ForEach(windowItems, id: \.element.id) { position, item in
                    VideoCell(item: item, entry: feed.pool.entry(for: item.id))
                        .frame(width: geometry.size.width, height: height)
                        .offset(y: CGFloat(position - feed.index) * height + dragY)
                }

                statusOverlay

                if feed.isUserPaused {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .glassEffect(.regular, in: .circle)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.rect)
            .gesture(dragGesture(size: geometry.size), including: isInteractive ? .all : .none)
            .onTapGesture {
                guard isInteractive, feed.current != nil else { return }
                withAnimation(Theme.snappy) { feed.togglePause() }
            }
        }
        .ignoresSafeArea()
        .focusable(isInteractive)
        .focused($crownFocused)
        .digitalCrownRotation(
            $crown,
            from: 0,
            through: Double(max(1, feed.items.count - 1)),
            by: 1,
            sensitivity: .low,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .digitalCrownAccessory(.hidden)
        .onChange(of: crown) { _, value in
            let target = Int(value.rounded())
            if target != feed.index { go(to: target) }
        }
        .onChange(of: feed.index) { _, index in
            if Int(crown.rounded()) != index { crown = Double(index) }
        }
        .onChange(of: isInteractive) { _, interactive in crownFocused = interactive }
        .onAppear {
            crown = Double(feed.index)
            crownFocused = isInteractive
        }
        .sensoryFeedback(.selection, trigger: swipeCount)
        .background(alignment: .bottom) { doubleTapShortcut }
    }

    // MARK: Pieces

    private var windowItems: [(offset: Int, element: MediaItem)] {
        guard !feed.items.isEmpty else { return [] }
        let lower = max(0, feed.index - 1)
        let upper = min(feed.items.count - 1, feed.index + 1)
        guard lower <= upper else { return [] }
        return (lower...upper).map { ($0, feed.items[$0]) }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        if feed.items.isEmpty {
            VStack(spacing: 10) {
                if feed.isLoading {
                    BreathingEmblem()
                } else if feed.loadFailed {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Button("Retry") { feed.retry() }
                        .buttonStyle(.glass)
                } else {
                    Image(systemName: "film.stack")
                        .font(.title2)
                        .foregroundStyle(Theme.accentGradient)
                    Text("No clips here")
                        .font(Theme.rounded(.footnote))
                        .foregroundStyle(.secondary)
                    Label("Swipe left", systemImage: "chevron.left")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .transition(.opacity)
        }
    }

    /// The system double-tap gesture triggers a view's primary action; give it one: next clip.
    private var doubleTapShortcut: some View {
        Button {
            go(to: feed.index + 1)
        } label: {
            Color.clear.frame(width: 1, height: 1)
        }
        .buttonStyle(.plain)
        .handGestureShortcut(.primaryAction)
        .disabled(!isInteractive)
        .accessibilityLabel("Next clip")
    }

    // MARK: Navigation

    private func go(to target: Int) {
        guard !feed.items.isEmpty else { return }
        let clamped = min(max(0, target), feed.items.count - 1)
        withAnimation(Theme.paging) {
            feed.index = clamped
            dragY = 0
        }
        crown = Double(clamped)
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                if axis == nil {
                    axis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
                }
                switch axis {
                case .vertical:
                    let dy = value.translation.height
                    let atStart = feed.index == 0 && dy > 0
                    let atEnd = feed.index >= feed.items.count - 1 && dy < 0
                    dragY = (atStart || atEnd) ? dy * 0.25 : dy   // rubber-band at the edges
                case .horizontal:
                    onHorizontalDrag(value.translation.width)
                case nil:
                    break
                }
            }
            .onEnded { value in
                defer { axis = nil }
                switch axis {
                case .vertical:
                    let travel = value.translation.height
                    let predicted = value.predictedEndTranslation.height
                    let threshold = size.height * 0.18
                    if travel < -threshold || predicted < -size.height * 0.5 {
                        swipeCount += 1
                        go(to: feed.index + 1)
                    } else if travel > threshold || predicted > size.height * 0.5 {
                        swipeCount += 1
                        go(to: feed.index - 1)
                    } else {
                        withAnimation(Theme.paging) { dragY = 0 }
                    }
                case .horizontal:
                    onHorizontalEnd(value.translation.width, value.predictedEndTranslation.width)
                case nil:
                    break
                }
            }
    }
}
