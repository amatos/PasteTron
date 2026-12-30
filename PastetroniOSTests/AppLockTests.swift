import Foundation
import LocalAuthentication
import SwiftData
import Testing

@testable import PastetroniOS

@MainActor
struct AppLockTests {
    @MainActor
    private final class FakeOwner: DeviceOwnerCheck {
        var method: UnlockMethod? = .faceID
        var answer: Result<Bool, any Error> = .success(true)
        var askCount = 0
        var duringCheck: () -> Void = {}

        func confirm(reason: String) async throws -> Bool {
            askCount += 1
            duringCheck()
            return try answer.get()
        }
    }

    private let cloud = FakeHistoryCloud()
    private let owner = FakeOwner()
    private let mirror: HistoryMirror
    private let lock: AppLock

    init() throws {
        let container = try MirrorDatabase.open(
            ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        mirror = try HistoryMirror(container: container, cloud: cloud)
        lock = AppLock(mirror: mirror, owner: owner)
    }

    /// The app is opened again after iOS closed it.
    private func reopened() throws -> AppLock {
        AppLock(mirror: try HistoryMirror(container: mirror.container, cloud: cloud), owner: owner)
    }

    @Test func theFirstRunAsksEvenWithoutTheLock() async throws {
        owner.answer = .success(false)
        try await lock.startMirror(withLock: false)
        await mirror.refresh()
        #expect(!mirror.hasStarted)
        #expect(cloud.callCount == 0)

        owner.answer = .success(true)
        try await lock.startMirror(withLock: false)
        #expect(mirror.hasStarted)
        #expect(!mirror.isLockOn)
        #expect(owner.askCount == 2)
        lock.lock()
        #expect(!lock.isLocked)
    }

    @Test func locksWhenTheUserLeaves() async throws {
        try await lock.startMirror(withLock: true)
        #expect(!lock.isLocked)
        lock.lock()
        #expect(lock.isLocked)
        await lock.unlockOnce()
        #expect(!lock.isLocked)
        #expect(try reopened().isLocked)
    }

    /// The prompt makes the app inactive and active again, which must not ask again.
    @Test func cancellingAsksAgainOnlyWithTheButton() async throws {
        try await lock.startMirror(withLock: true)
        lock.lock()
        owner.askCount = 0
        owner.answer = .success(false)
        await lock.unlockOnce()
        await lock.unlockOnce()
        #expect(lock.isLocked)
        #expect(lock.errorMessage == nil)
        #expect(owner.askCount == 1)

        owner.answer = .success(true)
        await lock.unlock()
        #expect(!lock.isLocked)
        lock.lock()
        await lock.unlockOnce()
        #expect(owner.askCount == 3)
    }

    @Test func aFailedCheckStaysLockedAndSaysWhy() async throws {
        try await lock.startMirror(withLock: true)
        lock.lock()
        owner.answer = .failure(LAError(.authenticationFailed))
        await lock.unlock()
        #expect(lock.isLocked)
        #expect(lock.errorMessage != nil)
    }

    @Test func askingForThePasscodeIsNotLeaving() async throws {
        try await lock.startMirror(withLock: true)
        lock.lock()
        owner.duringCheck = { lock.lock() }
        await lock.unlockOnce()
        #expect(!lock.isLocked)
    }

    @Test func turningTheLockOffNeedsTheOwner() async throws {
        try await lock.startMirror(withLock: false)
        try lock.turnOn()
        #expect(mirror.isLockOn)
        #expect(owner.askCount == 1)
        owner.answer = .success(false)
        try await lock.turnOff()
        #expect(mirror.isLockOn)
        owner.answer = .success(true)
        try await lock.turnOff()
        #expect(!mirror.isLockOn)
        #expect(try !reopened().isLocked)
    }

    @Test func theLockStaysOnWhenHistoryIsErased() async throws {
        try await lock.startMirror(withLock: true)
        await mirror.refresh()
        cloud.accountID = nil
        await mirror.refresh()
        #expect(mirror.isLockOn)
    }

    @Test func waitingChangesAreSentWhileLocked() async throws {
        try await lock.startMirror(withLock: true)
        await mirror.refresh()
        try await mirror.add(CapturedContent(text: "text"))
        lock.lock()
        await mirror.sendBeforeSuspension()
        #expect(lock.isLocked)
        #expect(cloud.sent.count == 1)
    }

    @Test func noticesWhenThePasscodeChanges() {
        #expect(lock.method == .faceID)
        owner.method = nil
        lock.updateMethod()
        #expect(lock.method == nil)
        owner.method = .passcode
        lock.updateMethod()
        #expect(lock.method?.lockTitle == "Require Passcode")
    }
}
