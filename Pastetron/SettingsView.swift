import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("History") {
                Picker("Show history in", selection: $settings.interfaceMode) {
                    Text("Side panel").tag(InterfaceMode.sidePanel)
                    Text("Window").tag(InterfaceMode.window)
                }
                if settings.interfaceMode == .sidePanel {
                    Picker("Screen edge", selection: $settings.panelEdge) {
                        Text("Left").tag(PanelEdge.left)
                        Text("Right").tag(PanelEdge.right)
                    }
                }
            }
            Section("General") {
                LaunchAtLoginToggle()
            }
            IgnoredAppsSection(settings: settings)
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .frame(minHeight: 460)
    }
}

/// macOS owns this setting, and the user can also change it in System Settings.
private struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        Toggle("Launch at login", isOn: Binding(get: { status == .enabled }, set: setEnabled))
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                status = SMAppService.mainApp.status
            }
        if status == .requiresApproval {
            Button("Approve in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
        }
        if let errorMessage {
            Text(errorMessage).foregroundStyle(.red)
        }
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        status = SMAppService.mainApp.status
    }
}

private struct IgnoredAppsSection: View {
    let settings: AppSettings

    @State private var isChoosingApp = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            ForEach(settings.ignoredApps, id: \.self) { bundleID in
                HStack {
                    Text(Self.name(of: bundleID))
                    Spacer()
                    Button("Remove", systemImage: "minus.circle") { settings.stopIgnoringApp(bundleID) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            Button("Add App…") { isChoosingApp = true }
                .fileImporter(isPresented: $isChoosingApp, allowedContentTypes: [.application], onCompletion: add)
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
        } header: {
            Text("Ignored Apps")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Copies made while one of these apps is in front are not recorded.")
                Text(
                    "Copies that an app marks as concealed or transient are never recorded, even if the app is not in this list. Many password managers, such as 1Password, mark their copies this way."
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
        }
    }

    private func add(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            guard let bundleID = Bundle(url: url)?.bundleIdentifier else {
                errorMessage = "\(url.lastPathComponent) has no bundle ID, so it can't be ignored."
                return
            }
            settings.ignoreApp(bundleID)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func name(of bundleID: String) -> String {
        if bundleID == "com.apple.Passwords.MenuBarExtra" { return "Passwords (menu bar)" }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return url.deletingPathExtension().lastPathComponent
    }
}
