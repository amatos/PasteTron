import LocalAuthentication
import Observation

/// Lets iOS check that the owner of the device is using it.
protocol DeviceOwnerCheck {
    /// How iOS would check, or nil if the device has no passcode.
    var method: UnlockMethod? { get }
    /// Returns false if the user cancelled.
    func confirm(reason: String) async throws -> Bool
}

enum UnlockMethod { case faceID, touchID, passcode }

struct SystemOwnerCheck: DeviceOwnerCheck {
    var method: UnlockMethod? {
        let context = LAContext()
        var error: NSError?
        if !context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error),
            (error as? LAError)?.code == .passcodeNotSet
        {
            return nil
        }
        // Also tells whether the user turned Face ID off for this app.
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .passcode }
        return switch context.biometryType {
        case .faceID: .faceID
        case .touchID: .touchID
        default: .passcode
        }
    }

    func confirm(reason: String) async throws -> Bool {
        do {
            return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel].contains(error.code) {
            return false
        }
    }
}

/// Keeps someone who has the unlocked device from opening the history. The changes that wait to be sent
/// are not affected.
@Observable
final class AppLock {
    private(set) var isLocked: Bool
    /// Nil if the device has no passcode. Then neither the lock nor the protection of the files works.
    private(set) var method: UnlockMethod?
    private(set) var errorMessage: String?
    private let mirror: HistoryMirror
    @ObservationIgnored private let owner: any DeviceOwnerCheck
    @ObservationIgnored private var isAsking = false
    /// Whether iOS asked since the app was locked. After that, only the button asks again.
    @ObservationIgnored private var hasAsked = false

    init(mirror: HistoryMirror, owner: any DeviceOwnerCheck = SystemOwnerCheck()) {
        self.mirror = mirror
        self.owner = owner
        isLocked = mirror.isLockOn
        method = owner.method
    }

    /// The user can change the passcode while the app is open.
    func updateMethod() {
        let method = owner.method
        if self.method != method { self.method = method }
    }

    /// The user left the app.
    func lock() {
        // Asking for the passcode can look like leaving the app.
        guard mirror.isLockOn, !isAsking else { return }
        isLocked = true
        hasAsked = false
        errorMessage = nil
    }

    /// Asks right away when the locked app opens.
    func unlockOnce() async {
        if !hasAsked { await unlock() }
    }

    func unlock() async {
        guard isLocked else { return }
        hasAsked = true
        if await confirm(String(localized: "Open your clipboard history")) { isLocked = false }
    }

    /// Without this check, someone could install the app again to get around the lock.
    func startMirror(withLock isLockOn: Bool) async throws {
        guard await confirm(String(localized: "Download your clipboard history")) else { return }
        try mirror.start(withLock: isLockOn)
    }

    func turnOn() throws { try mirror.setLock(true) }

    func turnOff() async throws {
        guard await confirm(String(localized: "Turn off the app lock")) else { return }
        try mirror.setLock(false)
    }

    private func confirm(_ reason: String) async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        errorMessage = nil
        do {
            return try await owner.confirm(reason: reason)
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

extension UnlockMethod {
    var lockTitle: String {
        switch self {
        case .faceID: String(localized: "Require Face ID")
        case .touchID: String(localized: "Require Touch ID")
        case .passcode: String(localized: "Require Passcode")
        }
    }

    var symbol: String {
        switch self {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .passcode: "lock"
        }
    }
}
