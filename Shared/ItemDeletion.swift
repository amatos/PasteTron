import Foundation
import SwiftData

/// An item that was deleted on this device while history syncs.
@Model
final class ItemDeletion {
    #Index<ItemDeletion>([\.syncID])
    var syncID: String = ""
    /// Copies made after this date are not affected.
    var date: Date = Date.distantPast
    var needsUpload: Bool = true
    var cloudRecord: Data?

    init(syncID: String, date: Date, cloudRecord: Data?) {
        self.syncID = syncID
        self.date = date
        self.cloudRecord = cloudRecord
    }
}
