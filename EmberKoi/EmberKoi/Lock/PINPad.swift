import SwiftUI

/// A compact 3×4 keypad sized to whatever watch it runs on (40 mm → 49 mm Ultra).
struct PINPad: View {
    let title: String
    var subtitle: String?
    let enteredCount: Int
    var isDisabled = false
    var shakes = 0
    let onDigit: (Int) -> Void
    let onDelete: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let spacing: CGFloat = 5
            let headerHeight: CGFloat = 34
            let keyHeight = max(24, (geometry.size.height - headerHeight - spacing * 4) / 4)

            VStack(spacing: spacing) {
                header
                    .frame(height: headerHeight)

                Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
                    ForEach(0..<3) { row in
                        GridRow {
                            ForEach(1...3, id: \.self) { column in
                                key(row * 3 + column, height: keyHeight)
                            }
                        }
                    }
                    GridRow {
                        Color.clear.frame(height: keyHeight)
                        key(0, height: keyHeight)
                        Button(action: onDelete) {
                            Image(systemName: "delete.left")
                                .font(.system(size: keyHeight * 0.38, weight: .semibold))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(KeyStyle(isSecondary: true))
                        .frame(height: keyHeight)
                        .accessibilityLabel("Delete")
                        .disabled(enteredCount == 0)
                    }
                }
                .disabled(isDisabled)
                .opacity(isDisabled ? 0.4 : 1)
            }
            .padding(.horizontal, 6)
        }
        .sensoryFeedback(.error, trigger: shakes)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(Theme.rounded(.footnote))
                .foregroundStyle(subtitle == nil ? .primary : .secondary)
                .contentTransition(.opacity)
            HStack(spacing: 8) {
                ForEach(0..<PINVault.length, id: \.self) { i in
                    Circle()
                        .fill(i < enteredCount ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(.white.opacity(0.18)))
                        .frame(width: 9, height: 9)
                        .scaleEffect(i < enteredCount ? 1.15 : 1)
                        .animation(Theme.snappy, value: enteredCount)
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .modifier(Shake(animatableData: CGFloat(shakes)))
            .animation(.linear(duration: 0.35), value: shakes)
            .accessibilityElement()
            .accessibilityLabel("\(enteredCount) of \(PINVault.length) digits entered")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4)
    }

    private func key(_ digit: Int, height: CGFloat) -> some View {
        Button {
            onDigit(digit)
        } label: {
            Text("\(digit)")
                .font(.system(size: height * 0.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(KeyStyle())
        .frame(height: height)
    }
}

private struct KeyStyle: ButtonStyle {
    var isSecondary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background {
                Capsule()
                    .fill(configuration.isPressed ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(.white.opacity(isSecondary ? 0.06 : 0.14)))
            }
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
