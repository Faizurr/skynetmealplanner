import AuthenticationServices
import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Emblem(size: 54)
                    .padding(.top, 6)

                Text(AppConfig.appName)
                    .font(Theme.rounded(.title3, weight: .bold))

                Text("Silent clips. Endless scroll.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if model.config == nil {
                    Text("Add your Reddit client ID to Config/App.xcconfig, then rebuild.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                } else {
                    Button {
                        Task { await model.signIn(using: webAuthenticationSession) }
                    } label: {
                        Group {
                            if model.isAuthenticating {
                                ProgressView()
                            } else {
                                Label("Connect Reddit", systemImage: "person.crop.circle.badge.checkmark")
                            }
                        }
                        .font(Theme.rounded(.footnote))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                    .disabled(model.isAuthenticating)
                    .padding(.top, 4)
                }

                if let error = model.authError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 8)
        }
        .background {
            RadialGradient(
                colors: [Palette.accent.opacity(0.35), Palette.deep, .black],
                center: .top,
                startRadius: 0,
                endRadius: 220
            )
            .ignoresSafeArea()
        }
    }
}
