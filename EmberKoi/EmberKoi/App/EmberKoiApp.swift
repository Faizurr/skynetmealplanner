import SwiftUI

@main
struct EmberKoiApp: App {
    @State private var model: AppModel

    init() {
        AppConfig.configureCaches()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        ZStack {
            switch model.phase {
            case .launching:
                Color.black.ignoresSafeArea()
            case .signedOut:
                SignInView()
                    .transition(.opacity)
            case .creatingPIN:
                CreatePINView()
                    .transition(.opacity)
            case .locked:
                UnlockView()
                    .transition(.opacity)
            case .unlocked:
                FeedScreen()
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
            }

            if isLuminanceReduced, model.phase == .unlocked {
                PrivacyCover()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.phase)
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.scenePhaseChanged(to: phase)
        }
        .onChange(of: isLuminanceReduced) { _, dimmed in
            model.feed.setSuspended(dimmed || scenePhase != .active)
        }
    }
}
