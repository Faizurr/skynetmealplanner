import AuthenticationServices
import Foundation
import Observation
import RedditCore
import SwiftUI

/// The session state machine:
///
///     signedOut ──sign in──▶ creatingPIN ──PIN set──▶ unlocked ◀──PIN──▶ locked
///         ▲                                              │
///         └──────────── one-tap sign out / 10 bad PINs ──┘
@Observable
final class AppModel {
    enum Phase: Equatable {
        case launching
        case signedOut
        case creatingPIN
        case locked
        case unlocked
    }

    private(set) var phase: Phase = .launching
    private(set) var isAuthenticating = false
    var authError: String?

    let vault = PINVault()
    let feed = FeedModel()
    let config = AppConfig.reddit

    private var client: RedditClient?
    private var backgroundedAt: Date?

    /// How long the app may sit wrist-down before the PIN is required again.
    private let relockGrace: TimeInterval = 20

    init() {
        feed.onSessionExpired = { [weak self] in self?.signOut() }
        bootstrap()
    }

    private func bootstrap() {
        guard let credentials = Keychain.value(Credentials.self, for: .credentials), let config else {
            wipeEverything()
            phase = .signedOut
            return
        }
        // Tokens without a PIN means sign-in was interrupted before a PIN was chosen.
        // Never let someone set a fresh PIN over an existing session.
        guard vault.hasPIN else {
            wipeEverything()
            phase = .signedOut
            return
        }
        client = makeClient(config: config, credentials: credentials)
        phase = .locked
    }

    // MARK: Sign in

    func signIn(using webAuth: WebAuthenticationSession) async {
        guard let config, !isAuthenticating else { return }
        isAuthenticating = true
        authError = nil
        defer { isAuthenticating = false }

        let state = RedditOAuth.randomState()
        do {
            let callback = try await webAuth.authenticate(
                using: RedditOAuth.authorizeURL(config: config, state: state),
                callbackURLScheme: config.callbackScheme,
                preferredBrowserSession: .ephemeral
            )
            let code = try RedditOAuth.authorizationCode(from: callback, expectedState: state)
            let credentials = try await RedditClient.exchange(code: code, config: config, session: AppConfig.session)
            Keychain.set(credentials, for: .credentials)
            client = makeClient(config: config, credentials: credentials)
            phase = .creatingPIN
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // User backed out; stay quiet.
        } catch OAuthError.denied {
            authError = "Access was declined."
        } catch {
            authError = "Couldn't sign in. Try again."
        }
    }

    // MARK: PIN

    func createPIN(_ pin: String) async {
        await vault.setPIN(pin)
        unlock()
    }

    func attemptUnlock(_ pin: String) async -> PINVault.Outcome {
        let outcome = await vault.verify(pin)
        switch outcome {
        case .unlocked: unlock()
        case .wiped: signOut()
        case .wrong, .lockedOut: break
        }
        return outcome
    }

    private func unlock() {
        guard let client else { signOut(); return }
        phase = .unlocked
        feed.attach(client)
    }

    func lock() {
        guard phase == .unlocked else { return }
        phase = .locked
        feed.suspendForLock()
    }

    // MARK: Lifecycle

    func scenePhaseChanged(to scenePhase: ScenePhase) {
        switch scenePhase {
        case .active:
            if let since = backgroundedAt, Date.now.timeIntervalSince(since) > relockGrace { lock() }
            backgroundedAt = nil
            feed.setSuspended(false)
        case .inactive:
            if backgroundedAt == nil { backgroundedAt = .now }
            feed.setSuspended(true)
        case .background:
            lock()
            feed.setSuspended(true)
        @unknown default:
            break
        }
    }

    // MARK: Sign out

    /// One tap, no confirmation: revoke tokens with Reddit, then erase every trace locally.
    func signOut() {
        if let client { Task { await client.revoke() } }
        client = nil
        feed.detach()
        wipeEverything()
        authError = nil
        phase = .signedOut
    }

    private func wipeEverything() {
        Keychain.wipe()
        vault.clear()
        FeedModel.clearPersistedState()
        URLCache.shared.removeAllCachedResponses()
    }

    private func makeClient(config: RedditOAuthConfig, credentials: Credentials) -> RedditClient {
        RedditClient(
            config: config,
            credentials: credentials,
            session: AppConfig.session,
            extractor: MediaExtractor(maxVideoHeight: 720)
        ) { updated in
            await MainActor.run {
                if let updated {
                    Keychain.set(updated, for: .credentials)
                } else {
                    Keychain.delete(.credentials)
                }
            }
        }
    }
}
