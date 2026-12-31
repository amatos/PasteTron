import SwiftUI

/// Explains that history can't be read or saved.
struct HistoryErrorNotice: View {
    let readError: String?
    let saveError: String?

    var body: some View {
        if readError != nil || saveError != nil {
            VStack(alignment: .leading, spacing: 8) {
                if let readError {
                    Label(
                        "PasteTron can't read all of your history. Old items may not be deleted, and changes from other devices may be missing. \(readError)",
                        systemImage: "exclamationmark.triangle")
                }
                if let saveError {
                    Label(
                        "PasteTron can't save your history. The latest changes will be lost if you quit now. \(saveError)",
                        systemImage: "exclamationmark.triangle")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .layoutPriority(1)
        }
    }
}
