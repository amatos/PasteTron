import CloudKit
import Testing

@testable import Pastetron

@MainActor
struct CloudSyncEngineTests {
    @Test(arguments: [
        (CKError.Code.serverRecordChanged, CloudSyncEngine.UploadResponse.takeNewerRecord),
        (.unknownItem, .createAgain),
        (.quotaExceeded, .report),
        (.zoneNotFound, .report),
        (.networkFailure, .waitForConnection),
        (.requestRateLimited, .tryAtNextCheck),
    ])
    func respondsToARefusedUpload(code: CKError.Code, expected: CloudSyncEngine.UploadResponse) {
        #expect(CloudSyncEngine.response(to: code) == expected)
    }
}
