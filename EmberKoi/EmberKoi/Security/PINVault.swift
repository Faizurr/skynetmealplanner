import CommonCrypto
import Foundation
import Observation

/// The app's own PIN — independent of the watch passcode.
///
/// * Stored only as a salted PBKDF2-SHA256 hash in the Keychain.
/// * Failed attempts survive relaunches (kept in the Keychain too).
/// * Escalating lockouts; the 10th wrong PIN wipes the session entirely.
@Observable
final class PINVault {
    static let length = 4
    static let wipeAfterFailures = 10

    enum Outcome: Equatable {
        case unlocked
        case wrong(attemptsLeft: Int)
        case lockedOut(until: Date)
        case wiped
    }

    nonisolated private struct Record: Codable, Sendable {
        let salt: Data
        let hash: Data
        let rounds: UInt32
    }

    nonisolated private struct Lockout: Codable, Sendable {
        var failures = 0
        var until: Date?
    }

    private(set) var hasPIN: Bool
    private(set) var lockedUntil: Date?
    private var lockout: Lockout {
        didSet {
            Keychain.set(lockout, for: .lockout)
            lockedUntil = lockout.until
        }
    }

    init() {
        hasPIN = Keychain.data(for: .pin) != nil
        let stored = Keychain.value(Lockout.self, for: .lockout) ?? Lockout()
        lockout = stored
        lockedUntil = stored.until
    }

    func setPIN(_ pin: String) async {
        let salt = PINCrypto.randomSalt()
        let rounds = PINCrypto.rounds
        let hash = await Task.detached(priority: .userInitiated) {
            PINCrypto.derive(pin: pin, salt: salt, rounds: rounds)
        }.value
        Keychain.set(Record(salt: salt, hash: hash, rounds: rounds), for: .pin)
        lockout = Lockout()
        hasPIN = true
    }

    func verify(_ pin: String, now: Date = .now) async -> Outcome {
        if let until = lockout.until, until > now { return .lockedOut(until: until) }
        guard let record = Keychain.value(Record.self, for: .pin) else { return .wiped }

        let salt = record.salt, rounds = record.rounds
        let candidate = await Task.detached(priority: .userInitiated) {
            PINCrypto.derive(pin: pin, salt: salt, rounds: rounds)
        }.value

        if PINCrypto.constantTimeEquals(candidate, record.hash) {
            lockout = Lockout()
            return .unlocked
        }

        var next = lockout
        next.failures += 1
        if next.failures >= Self.wipeAfterFailures {
            clear()
            return .wiped
        }
        next.until = Self.penalty(forFailures: next.failures).map { now.addingTimeInterval($0) }
        lockout = next
        if let until = next.until { return .lockedOut(until: until) }
        return .wrong(attemptsLeft: Self.wipeAfterFailures - next.failures)
    }

    func clear() {
        Keychain.delete(.pin)
        Keychain.delete(.lockout)
        lockout = Lockout()
        hasPIN = false
    }

    /// 4 free tries, then 30s → 1m → 5m → 15m → 1h.
    static func penalty(forFailures failures: Int) -> TimeInterval? {
        switch failures {
        case ..<5: nil
        case 5: 30
        case 6: 60
        case 7: 300
        case 8: 900
        default: 3600
        }
    }
}

nonisolated enum PINCrypto {
    /// Tuned so a verify takes roughly a quarter second on an Apple Watch.
    static let rounds: UInt32 = 60_000

    static func randomSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    static func derive(pin: String, salt: Data, rounds: UInt32) -> Data {
        let password = Array(pin.utf8).map(Int8.init(bitPattern:))
        var derived = [UInt8](repeating: 0, count: 32)
        salt.withUnsafeBytes { saltBuffer in
            _ = CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                password, password.count,
                saltBuffer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                rounds,
                &derived, derived.count
            )
        }
        return Data(derived)
    }

    static func constantTimeEquals(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
