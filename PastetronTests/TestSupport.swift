import AppKit
import SwiftData
import Testing
import UniformTypeIdentifiers

@testable import Pastetron

extension NSPasteboard.PasteboardType {
    static let concealed = Self("org.nspasteboard.ConcealedType")
    static let transient = Self("org.nspasteboard.TransientType")
}

/// An isolated clipboard, history and settings, so tests never touch the user's own.
@MainActor
final class TestEnvironment {
    let pasteboard = NSPasteboard.withUniqueName()
    let container: ModelContainer
    let store: HistoryStore
    let settings: AppSettings
    var frontmostApp: String? = "com.example.editor"
    var accessBehavior = NSPasteboard.AccessBehavior.alwaysAllow
    private(set) lazy var monitor = ClipboardMonitor(
        settings: settings,
        store: store,
        pasteboard: pasteboard,
        frontmostApp: { [unowned self] in frontmostApp },
        accessBehavior: { [unowned self] in accessBehavior }
    )
    private let suiteName = UUID().uuidString

    init(onboarded: Bool = true) throws {
        container = try HistoryDatabase.open(
            ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        settings = AppSettings(defaults: UserDefaults(suiteName: suiteName)!)
        store = HistoryStore(container: container, settings: settings)
        settings.hasCompletedOnboarding = onboarded
        _ = monitor
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func items() throws -> [ClipboardItem] {
        try container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]))
    }

    func copy(_ values: [NSPasteboard.PasteboardType: String]) {
        let item = NSPasteboardItem()
        for (type, value) in values { item.setString(value, forType: type) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }
}

enum ImagePattern { case solid, halfTransparent, noise }

/// Draws an image. The right half of `halfTransparent` is empty.
func image(
    _ type: UTType, width: Int = 40, height: Int = 20, pattern: ImagePattern = .solid, orientation: Int = 1
) throws -> Data {
    let alpha: CGImageAlphaInfo = pattern == .halfTransparent ? .premultipliedLast : .noneSkipLast
    let context = try #require(
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue))
    context.setFillColor(NSColor.systemRed.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: pattern == .halfTransparent ? width / 2 : width, height: height))
    if pattern == .noise {
        let pixels = try #require(context.data).bindMemory(to: UInt8.self, capacity: width * height * 4)
        for index in 0..<width * height * 4 { pixels[index] = .random(in: 0...255) }
    }
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    let properties = [kCGImagePropertyOrientation: orientation] as CFDictionary
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), properties)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@MainActor
func waitUntil(
    _ condition: () throws -> Bool, sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    for _ in 0..<100 {
        if try condition() { return }
        try await Task.sleep(for: .milliseconds(50))
    }
    Issue.record("Timed out", sourceLocation: sourceLocation)
}

@MainActor
func click(_ point: CGPoint, in window: NSWindow) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        window.sendEvent(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
}
