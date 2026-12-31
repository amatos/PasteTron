import CloudKit
import Foundation
import SwiftData
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import PastetroniOS

/// Adding entries, and deleting history from iCloud.
@MainActor
struct EntryTests {
    private let cloud = FakeHistoryCloud()
    private let container: ModelContainer
    private let mirror: HistoryMirror

    init() async throws {
        container = try MirrorDatabase.open(
            ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        mirror = try HistoryMirror(container: container, cloud: cloud)
        try mirror.start()
        await mirror.refresh()
    }

    private func items() throws -> [ClipboardItem] {
        try container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.copiedAt)]))
    }

    private static func picture(_ size: CGFloat = 40) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size / 2), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
    }

    // MARK: Adding

    @Test func anEntryReachesICloudWithAllItsDetails() async throws {
        let png = try #require(Self.picture().pngData())
        try await mirror.add(CapturedContent(image: CapturedImage(data: png, type: "public.png")))
        #expect(try items().map(\.needsUpload) == [true])
        await mirror.refresh()
        #expect(try items().map(\.needsUpload) == [false])

        let record = try #require(cloud.sent.first)
        guard case .copied(_, let source) = HistoryRecord.change(in: record) else {
            Issue.record("Not an item")
            return
        }
        #expect(source?.name == "PasteTron")
        #expect(source?.color == 0x951F2D)
        let details = HistoryRecord.details(of: record)
        #expect(details.size == png.count)
        #expect(details.imageWidth == 40)
        #expect(details.imageHeight == 20)
        #expect(details.preview != nil)
        #expect(HistoryRecord.content(of: record)?.image?.data == png)

        await mirror.refresh()
        #expect(cloud.sent.count == 1)
        #expect(try items().count == 1)
    }

    @Test func largeContentIsUploadedAndItsFilesAreDeleted() async throws {
        let content = CapturedContent(text: String(repeating: "a", count: 300_000), rtf: Data(count: 300_000))
        try await mirror.add(content)
        await mirror.refresh()
        #expect(HistoryRecord.content(of: try #require(cloud.sent.first)) == content)
        let left = try? FileManager.default.contentsOfDirectory(atPath: HistoryMirror.uploadFolder.path)
        #expect((left ?? []).isEmpty)
    }

    @Test func entriesThatAreTooLargeAreRefused() async throws {
        let content = CapturedContent(text: String(repeating: "a", count: CapturedContent.maximumSize + 1))
        await #expect(throws: EntryError.tooLarge) { try await mirror.add(content) }
        #expect(try items().isEmpty)
    }

    @Test func aBrokenImageIsRefused() async throws {
        let content = CapturedContent(image: CapturedImage(data: Data("no image".utf8), type: "public.png"))
        await #expect(throws: EntryError.unreadable) { try await mirror.add(content) }
    }

    @Test func anEntryAddedWithoutAConnectionIsSentAfterARestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var mirror = try HistoryMirror(container: MirrorDatabase.open(in: folder), cloud: cloud)
        try mirror.start()
        await mirror.refresh()
        cloud.isOffline = true
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        #expect(mirror.status == .noConnection)

        mirror = try HistoryMirror(container: MirrorDatabase.open(in: folder), cloud: cloud)
        #expect(mirror.hasHistory)
        let entry = try #require(try mirror.context.fetch(HistoryMirror.waitingEntries).first)
        #expect(try await mirror.content(of: entry).text == "text")
        cloud.isOffline = false
        await mirror.refresh()
        #expect(cloud.sent.count == 1)
        #expect(try mirror.context.fetchCount(HistoryMirror.waitingEntries) == 0)
    }

    @Test func aFailedUploadIsTriedAgainAndDoesNotBlockOthers() async throws {
        cloud.isOffline = true
        try await mirror.add(CapturedContent(text: "first"))
        try await mirror.add(CapturedContent(text: "second"))
        await mirror.refresh()
        let first = try #require(try items().first { $0.text == "first" })
        cloud.refused = [first.syncID!: CKError(.quotaExceeded)]
        cloud.isOffline = false
        await mirror.refresh()
        #expect(mirror.status.problem != nil)
        #expect(try items().map(\.needsUpload) == [true, false])

        cloud.refused = [:]
        await mirror.refresh()
        #expect(mirror.status == .upToDate)
        #expect(try items().map(\.needsUpload) == [false, false])
    }

    @Test func aLostAnswerDoesNotAddTheEntryTwice() async throws {
        cloud.losesAnswers = true
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        #expect(try items().map(\.needsUpload) == [true])
        cloud.losesAnswers = false
        await mirror.refresh()
        #expect(try items().map(\.needsUpload) == [false])
        #expect(cloud.sent.count == 1)
    }

    @Test func anEntryRemovedDuringItsUploadIsDeletedEverywhere() async throws {
        cloud.isOffline = true
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        cloud.isOffline = false
        cloud.beforeSend = { try? mirror.remove(try #require(try items().first)) }
        await mirror.refresh()
        await mirror.refresh()
        #expect(try items().isEmpty)
        guard case .deleted = HistoryRecord.change(in: try #require(cloud.sent.last)) else {
            Issue.record("Still in iCloud")
            return
        }
    }

    @Test func waitingEntriesExpireWithoutBeingSent() async throws {
        cloud.isOffline = true
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        try items().first?.copiedAt = .now.addingTimeInterval(-25 * 3600)
        try mirror.save()
        cloud.isOffline = false
        await mirror.refresh()
        #expect(try items().isEmpty)
        #expect(cloud.sent.isEmpty)
    }

    @Test func waitingEntriesSurviveAnExpiredToken() async throws {
        cloud.isOffline = true
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        cloud.isOffline = false
        cloud.changesError = CKError(.changeTokenExpired)
        await mirror.refresh()
        #expect(try items().map(\.needsUpload) == [false])
        #expect(cloud.sent.count == 1)
    }

    /// Another device deletes the history, or the user signs out.
    @Test(arguments: [true, false])
    func theUserLearnsHowManyEntriesWereLost(isDeleted: Bool) async throws {
        cloud.isOffline = true
        try await mirror.add(CapturedContent(text: "first"))
        try await mirror.add(CapturedContent(text: "second"))
        await mirror.refresh()
        cloud.isOffline = false
        if isDeleted { cloud.state?.limits = nil } else { cloud.accountID = nil }
        await mirror.refresh()
        #expect(try items().isEmpty)
        #expect(cloud.sent.isEmpty)
        #expect(try HistoryMirror(container: container, cloud: cloud).lostEntryCount == 2)
        mirror.forgetLostEntries()
        #expect(mirror.lostEntryCount == 0)
    }

    @Test func entriesNeedAMacThatSyncs() async throws {
        #expect(mirror.hasHistory)
        cloud.state?.limits = nil
        await mirror.refresh()
        #expect(!mirror.hasHistory)
        await #expect(throws: EntryError.syncOff) { try await mirror.add(CapturedContent(text: "text")) }
    }

    @Test func historyDeletedWhileAnEntryIsAdded() async throws {
        let png = try #require(Self.picture(2000).pngData())
        let adding = Task { try await mirror.add(CapturedContent(image: CapturedImage(data: png, type: "public.png"))) }
        await Task.yield()
        try mirror.erase(mirror.progress())
        try mirror.save()
        await #expect(throws: EntryError.syncOff) { try await adding.value }
        #expect(try items().isEmpty)
    }

    // MARK: Pasting

    private func provider(_ values: [UTType: Data]) -> NSItemProvider {
        let provider = NSItemProvider()
        for (type, data) in values {
            provider.registerDataRepresentation(for: type, visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
        }
        return provider
    }

    @Test func pastingFollowsTheRulesOfTheMacApp() async throws {
        let png = try #require(Self.picture().pngData())
        let link = Data("https://example.com/image.png".utf8)
        let text = Data("text".utf8)
        #expect(try await CapturedContent(pasting: [provider([.utf8PlainText: text])]) == CapturedContent(text: "text"))
        #expect(
            try await CapturedContent(pasting: [
                provider([.utf8PlainText: text, .rtf: Data("r".utf8), .html: Data("h".utf8)])
            ])
                == CapturedContent(text: "text", rtf: Data("r".utf8), html: Data("h".utf8)))
        // A picture of the text, and the address of an image.
        #expect(try await CapturedContent(pasting: [provider([.utf8PlainText: text, .png: png])]).image == nil)
        #expect(
            try await CapturedContent(pasting: [provider([.url: link, .png: png])])
                == CapturedContent(image: CapturedImage(data: png, type: "public.png")))
        #expect(
            try await CapturedContent(pasting: [provider([.url: link])])
                == CapturedContent(text: "https://example.com/image.png", urlString: "https://example.com/image.png"))
    }

    @Test func pastingRefusesWhatTheMacAppDoesNotRecord() async throws {
        await #expect(throws: EntryError.unreadable) { try await CapturedContent(pasting: []) }
        await #expect(throws: EntryError.unreadable) {
            try await CapturedContent(pasting: [provider([.pdf: Data("pdf".utf8)])])
        }
        await #expect(throws: EntryError.tooLarge) {
            try await CapturedContent(pasting: [
                provider([.utf8PlainText: Data(count: CapturedContent.maximumSize + 1)])
            ])
        }
    }

    /// A file as the Files app offers it, directly and through the clipboard.
    @Test(arguments: [false, true])
    func filesAreRefusedUnlessTheyAreImages(isThroughClipboard: Bool) async throws {
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        func paste(_ type: UTType, _ data: Data) async throws -> CapturedContent {
            let url = folder.appending(path: UUID().uuidString)
            try data.write(to: url)
            let provider = NSItemProvider()
            provider.registerFileRepresentation(for: type, visibility: .all, openInPlace: true) { completion in
                completion(url, true, nil)
                return nil
            }
            guard isThroughClipboard else { return try await CapturedContent(pasting: [provider]) }
            pasteboard.setItemProviders([provider], localOnly: true, expirationDate: nil)
            return try await CapturedContent(pasting: pasteboard.itemProviders)
        }
        await #expect(throws: EntryError.file) { try await paste(.utf8PlainText, Data("text".utf8)) }
        await #expect(throws: EntryError.file) { try await paste(.pdf, Data("pdf".utf8)) }
        let png = try #require(Self.picture().pngData())
        #expect(try await paste(.png, png).image?.data == png)
    }

    @Test func thePathOfAFileIsNotALink() async throws {
        let file = provider([.fileURL: Data("file:///private/secret.zip".utf8)])
        await #expect(throws: EntryError.file) { try await CapturedContent(pasting: [file]) }
    }

    /// "Paste" in the menu and the suggestions of the keyboard.
    @Test func theTextFieldHandsOverWhatItCannotInsert() throws {
        let view = EntryTextView()
        view.pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: view.pasteboard.name) }
        var pasteCount = 0
        view.onPaste = { _ in pasteCount += 1 }
        let png = try #require(Self.picture().pngData())

        // Browsers add the address of a copied image.
        let image = provider([.png: png, .url: Data("https://example.com/a.png".utf8)])
        view.pasteboard.setItemProviders([image], localOnly: true, expirationDate: nil)
        #expect(view.canPerformAction(#selector(UITextView.paste(_:)), withSender: nil))
        #expect(view.canPaste([image]))
        view.paste(nil)
        view.paste(itemProviders: [image])
        view.paste(itemProviders: [provider([.fileURL: Data("file:///private/secret.zip".utf8)])])
        #expect(pasteCount == 3)
        #expect(view.text.isEmpty)

        // Spreadsheet cells come with a picture of their text.
        let cells = provider([.utf8PlainText: Data("text".utf8), .png: png])
        view.pasteboard.setItemProviders([cells], localOnly: true, expirationDate: nil)
        view.paste(nil)
        view.paste(itemProviders: [cells])
        #expect(pasteCount == 3)
    }

    @Test func writtenTextCanBeALink() {
        #expect(CapturedContent(writtenText: " \n") == nil)
        #expect(CapturedContent(writtenText: "text") == CapturedContent(text: "text"))
        #expect(CapturedContent(writtenText: "https://example.com")?.urlString == "https://example.com")
    }

    @Test func theDraftStaysUntilItIsClosed() {
        let draft = EntryDraft()
        draft.isOpen = true
        #expect(draft.content == nil)
        draft.paste(CapturedContent(text: "https://example.com", urlString: "https://example.com"))
        #expect(draft.text == "https://example.com")
        #expect(draft.pasted == nil)
        let rich = CapturedContent(text: "rich", rtf: Data("rtf".utf8))
        draft.paste(rich)
        #expect(draft.content == rich)
        draft.isOpen = false
        #expect(draft.content == nil)
        #expect(draft.text.isEmpty)
    }

    // MARK: Deleting from iCloud

    @Test func deletingTurnsSyncOffFirst() async throws {
        let oldID = cloud.state?.historyID
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        try await mirror.deleteFromCloud()
        #expect(cloud.steps == ["save", "delete"])
        #expect(cloud.state?.historyID != oldID)
        #expect(cloud.state?.limits == nil)
        #expect(try items().isEmpty)
        #expect(mirror.status == .syncOff)
        #expect(!mirror.isDeletionPending)
        #expect(!mirror.hasHistory)
    }

    @Test func nothingIsDeletedOrQueuedWithoutAConnection() async throws {
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        let state = cloud.state
        cloud.isOffline = true
        await #expect {
            try await mirror.deleteFromCloud()
        } throws: { error in
            if case DeletionError.noConnection = error { true } else { false }
        }
        cloud.isOffline = false
        await mirror.refresh()
        #expect(cloud.steps.isEmpty)
        #expect(cloud.state == state)
        #expect(try items().count == 1)
        #expect(!mirror.isDeletionPending)
    }

    /// The first step fails, so that nothing must happen later either.
    @Test func aRefusedDeletionIsNotTriedAgain() async throws {
        cloud.stateError = CKError(.serverRecordChanged)
        await #expect(throws: DeletionError.self) { try await mirror.deleteFromCloud() }
        await mirror.refresh()
        #expect(cloud.steps.isEmpty)
        #expect(!mirror.isDeletionPending)
        #expect(mirror.status == .upToDate)
    }

    @Test func anInterruptedDeletionIsFinishedTheNextTime() async throws {
        try await mirror.add(CapturedContent(text: "text"))
        await mirror.refresh()
        cloud.breaksAfterState = true
        await #expect {
            try await mirror.deleteFromCloud()
        } throws: { error in
            if case DeletionError.incomplete = error { true } else { false }
        }
        #expect(try items().isEmpty)
        #expect(mirror.isDeletionPending)

        cloud.isOffline = false
        let reopened = try HistoryMirror(container: container, cloud: cloud)
        #expect(reopened.isDeletionPending)
        await reopened.refresh()
        #expect(cloud.steps == ["save", "delete"])
        #expect(!reopened.isDeletionPending)
    }

    @Test func aDeletionWhoseAnswerIsLostIsStillFinished() async throws {
        cloud.stateError = CKError(.networkFailure)
        cloud.losesAnswers = true
        try await mirror.deleteFromCloud()
        #expect(cloud.steps == ["delete"])
        #expect(mirror.status == .syncOff)
    }
}
