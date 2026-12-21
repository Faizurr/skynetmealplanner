import SwiftUI

enum Theme {
    static let accent = Palette.accent
    static let accentGradient = LinearGradient(
        colors: [Palette.accent, Palette.accent2],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let paging = Animation.spring(duration: 0.36, bounce: 0.14)
    static let snappy = Animation.spring(duration: 0.28, bounce: 0.1)

    static func rounded(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}

/// The app's emblem (a downscaled copy of the random icon) with a soft glow.
struct Emblem: View {
    var size: CGFloat = 44

    var body: some View {
        Image("Emblem")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .shadow(color: Palette.accent.opacity(0.55), radius: size * 0.3)
            .accessibilityHidden(true)
    }
}

/// A breathing emblem used while the first clips load.
struct BreathingEmblem: View {
    @State private var breathe = false

    var body: some View {
        Emblem(size: 40)
            .scaleEffect(breathe ? 1.08 : 0.92)
            .opacity(breathe ? 1 : 0.6)
            .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: breathe)
            .onAppear { breathe = true }
            .accessibilityLabel("Loading")
    }
}

/// Horizontal shake for wrong PINs.
struct Shake: GeometryEffect {
    var amount: CGFloat = 8
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: amount * sin(animatableData * .pi * 4), y: 0))
    }
}
