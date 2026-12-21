import SwiftUI

/// Shown on every launch and after the watch has been lowered for a while.
struct UnlockView: View {
    @Environment(AppModel.self) private var model
    @State private var entry = ""
    @State private var shakes = 0
    @State private var isVerifying = false
    @State private var message: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = model.vault.lockedUntil.map { $0.timeIntervalSince(context.date) } ?? 0
            let lockedOut = remaining > 0

            PINPad(
                title: lockedOut ? "Locked" : "Enter PIN",
                subtitle: lockedOut ? "Try in \(Self.format(remaining))" : message,
                enteredCount: entry.count,
                isDisabled: lockedOut || isVerifying,
                shakes: shakes,
                onDigit: append,
                onDelete: { if !entry.isEmpty { entry.removeLast() } }
            )
        }
        .background(Palette.deep.ignoresSafeArea())
    }

    private func append(_ digit: Int) {
        guard entry.count < PINVault.length, !isVerifying else { return }
        entry.append(String(digit))
        guard entry.count == PINVault.length else { return }

        isVerifying = true
        let pin = entry
        Task {
            let outcome = await model.attemptUnlock(pin)
            isVerifying = false
            entry = ""
            switch outcome {
            case .unlocked, .wiped:
                break
            case .wrong(let attemptsLeft):
                message = attemptsLeft <= 5 ? "\(attemptsLeft) left" : "Wrong PIN"
                withAnimation { shakes += 1 }
            case .lockedOut:
                message = nil
                withAnimation { shakes += 1 }
            }
        }
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return total >= 60 ? "\(total / 60)m \(total % 60)s" : "\(total)s"
    }
}

/// Mandatory right after the first sign-in. Enter twice to confirm.
struct CreatePINView: View {
    @Environment(AppModel.self) private var model
    @State private var first: String?
    @State private var entry = ""
    @State private var shakes = 0
    @State private var mismatch = false
    @State private var isSaving = false

    var body: some View {
        PINPad(
            title: first == nil ? "Create a PIN" : "Confirm PIN",
            subtitle: mismatch ? "Didn't match" : nil,
            enteredCount: entry.count,
            isDisabled: isSaving,
            shakes: shakes,
            onDigit: append,
            onDelete: { if !entry.isEmpty { entry.removeLast() } }
        )
        .background(Palette.deep.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: isSaving) { _, saving in saving }
    }

    private func append(_ digit: Int) {
        guard entry.count < PINVault.length, !isSaving else { return }
        entry.append(String(digit))
        guard entry.count == PINVault.length else { return }

        if let first {
            if first == entry {
                isSaving = true
                let pin = entry
                Task { await model.createPIN(pin) }
            } else {
                self.first = nil
                entry = ""
                mismatch = true
                withAnimation { shakes += 1 }
            }
        } else {
            first = entry
            entry = ""
            mismatch = false
        }
    }
}

/// Covers the feed whenever the watch drops into Always-On, so nothing shows on a lowered wrist.
struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Color.black
            Emblem(size: 30).opacity(0.35)
        }
        .ignoresSafeArea()
    }
}
