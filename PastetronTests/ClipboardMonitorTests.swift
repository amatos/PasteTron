import AppKit
import Testing

@testable import Pastetron

@MainActor
struct ClipboardMonitorTests {
    @Test func recordsEachCopyOnce() throws {
        let environment = try TestEnvironment()
        environment.copy([.string: "one"])
        environment.monitor.check()
        environment.monitor.check()
        environment.copy([.string: "two"])
        environment.monitor.check()
        #expect(try environment.items().map(\.text) == ["two", "one"])
        #expect(try environment.items().map(\.sourceApp) == ["com.example.editor", "com.example.editor"])
    }

    @Test func doesNotRecordWhatWasCopiedBeforeLaunch() throws {
        let environment = try TestEnvironment()
        environment.copy([.string: "earlier"])
        let monitor = ClipboardMonitor(
            settings: environment.settings, store: environment.store, pasteboard: environment.pasteboard)
        monitor.check()
        #expect(try environment.items().isEmpty)
    }

    @Test(arguments: [true, false])
    func recordsOtherDevicesOnlyIfAllowed(isAllowed: Bool) throws {
        let environment = try TestEnvironment()
        environment.settings.recordsOtherDevices = isAllowed
        environment.copy([.string: "from iPhone", ClipboardMonitor.otherDeviceType: ""])
        environment.monitor.check()
        environment.copy([.string: "from this Mac"])
        environment.monitor.check()
        #expect(
            try environment.items().map(\.text) == (isAllowed ? ["from this Mac", "from iPhone"] : ["from this Mac"]))
    }

    @Test func skipsIgnoredApps() throws {
        let environment = try TestEnvironment()
        environment.frontmostApp = "com.apple.Passwords"
        environment.copy([.string: "secret"])
        environment.monitor.check()
        #expect(try environment.items().isEmpty)
    }

    @Test func skipsCopyWhenUserJustLeftAnIgnoredApp() throws {
        let environment = try TestEnvironment()
        environment.frontmostApp = "com.apple.Passwords"
        environment.monitor.check()
        environment.copy([.string: "secret"])
        environment.frontmostApp = "com.example.editor"
        environment.monitor.check()
        #expect(try environment.items().isEmpty)

        environment.copy([.string: "fine"])
        environment.monitor.check()
        #expect(try environment.items().map(\.text) == ["fine"])
    }

    @Test func choosingAnItemCopiesItWithoutRecordingItAgain() throws {
        let environment = try TestEnvironment()
        environment.copy([.string: "one"])
        environment.monitor.check()
        environment.copy([.string: "two"])
        environment.monitor.check()

        let oldest = try #require(try environment.items().last)
        environment.monitor.copy(oldest)
        environment.monitor.check()
        #expect(environment.pasteboard.string(forType: .string) == "one")
        #expect(try environment.items().count == 2)
    }

    @Test(arguments: [
        (NSPasteboard.AccessBehavior.ask, ClipboardMonitor.Access.asksEveryTime),
        (.alwaysDeny, .denied),
    ])
    func recordsNothingWithoutAccess(behavior: NSPasteboard.AccessBehavior, access: ClipboardMonitor.Access) throws {
        let environment = try TestEnvironment()
        environment.accessBehavior = behavior
        environment.copy([.string: "text"])
        environment.monitor.check()
        #expect(environment.monitor.access == access)
        #expect(try environment.items().isEmpty)

        environment.accessBehavior = .alwaysAllow
        environment.monitor.check()
        #expect(environment.monitor.access == .allowed)
        #expect(try environment.items().isEmpty, "Copies made without access stay unrecorded")
    }

    @Test func recordsNothingUntilSetupIsComplete() throws {
        let environment = try TestEnvironment(onboarded: false)
        environment.copy([.string: "before"])
        environment.monitor.check()
        #expect(environment.monitor.access == .setupNeeded)

        environment.monitor.completeSetup()
        environment.monitor.check()
        #expect(environment.monitor.access == .allowed)
        #expect(environment.settings.hasCompletedOnboarding)
        #expect(try environment.items().isEmpty)

        environment.copy([.string: "after"])
        environment.monitor.check()
        #expect(try environment.items().map(\.text) == ["after"])
    }
}
