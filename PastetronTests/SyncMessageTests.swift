import CloudKit
import Testing

@testable import Pastetron

@MainActor
struct SyncMessageTests {
    @Test func explainsHowToTurnOnICloud() {
        let message = SyncMessage(CloudError.noAccount, during: .turnOn)
        #expect(message.text == "PasteTron can't use iCloud")
        #expect(message.steps.count == 3)
        #expect(message.steps.last?.contains("turn on sync") == true)
    }

    @Test func afterAFailedDeletionTheStepsDoNotSayToTurnOnSync() {
        let message = SyncMessage(CloudError.noAccount, during: .delete)
        #expect(message.steps.count == 3)
        #expect(message.steps.allSatisfy { !$0.contains("sync") })
    }

    @Test(arguments: [SyncMessage.Action.turnOn, .delete])
    func otherErrorsHaveNoSteps(action: SyncMessage.Action) {
        let errors: [any Error] = [
            CloudError.noConnection, CKError(.networkFailure), CKError(.quotaExceeded), CancellationError(),
        ]
        for error in errors {
            let message = SyncMessage(error, during: action)
            #expect(message.steps.isEmpty)
            #expect(message.text == CloudError.readable(error).localizedDescription)
        }
    }

    @Test func findsSystemSettings() {
        #expect(SystemSettings.url != nil)
    }
}
