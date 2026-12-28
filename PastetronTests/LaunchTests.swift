import AppKit
import Testing

@testable import Pastetron

@MainActor
struct LaunchTests {
    private func openEvent(launchedAs reason: OSType? = nil) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: kCoreEventClass, eventID: kAEOpenApplication, targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let reason {
            event.setParam(NSAppleEventDescriptor(enumCode: reason), forKeyword: keyAEPropData)
        }
        return event
    }

    @Test func recognizesLaunchAtLogin() {
        #expect(AppDelegate.isLoginLaunch(openEvent(launchedAs: keyAELaunchedAsLogInItem)))
    }

    @Test func treatsOtherLaunchesAsOpenedByTheUser() {
        #expect(!AppDelegate.isLoginLaunch(openEvent()))
        #expect(!AppDelegate.isLoginLaunch(nil))
    }
}
