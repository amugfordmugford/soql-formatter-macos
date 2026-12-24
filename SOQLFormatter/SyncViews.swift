//
//  SyncViews.swift
//  SOQLFormatter
//

import SwiftUI
import AppKit

/// The Settings window.
struct SyncSettingsView: View {
    let library: QueryLibrary
    let schema: SchemaLibrary

    var body: some View {
        Form {
            Section {
                if let folder = library.syncFolder {
                    LabeledContent("Folder") {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(serviceName(for: folder) ?? folder.lastPathComponent)
                            Text((folder.path as NSString).abbreviatingWithTildeInPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    if serviceName(for: folder) == nil {
                        Label("This doesn't look like an iCloud Drive, Dropbox or OneDrive folder, so it may not reach your other devices.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                if let error = library.syncError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                } else if let date = library.lastSynced {
                    LabeledContent("Last synced", value: date.formatted(date: .omitted, time: .shortened))
                }
                HStack {
                    Button(library.syncFolder == nil ? "Choose Folder…" : "Change Folder…", action: chooseFolder)
                    if library.syncFolder != nil {
                        Button("Sync Now") {
                            library.sync()
                            schema.sync()
                        }
                        Spacer()
                        Button("Stop Syncing") { library.stopSyncing() }
                    }
                }
            } header: {
                Text("Sync")
            } footer: {
                Text("Choose the same iCloud Drive, Dropbox or OneDrive folder on each Mac. Saved queries and imported field names are synced, never the values you paste.")
                    .foregroundStyle(.secondary)
            }
            SchemaSettingsSection(schema: schema)
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Sync Here"
        panel.message = "Choose a folder in iCloud Drive, Dropbox or OneDrive."
        if panel.runModal() == .OK, let folder = panel.url {
            library.startSyncing(with: folder)
        }
    }
}

/// The line at the bottom of the sidebar. Opens Settings when clicked.
struct SyncStatusView: View {
    let library: QueryLibrary

    var body: some View {
        SettingsLink {
            Label(title, systemImage: icon)
                .font(.callout)
                .foregroundStyle(library.syncError == nil ? Color.secondary : Color.red)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(12)
        .help(library.syncError ?? "Open sync settings")
    }

    private var title: String {
        if library.syncError != nil { return "Sync problem" }
        guard let folder = library.syncFolder else { return "Set up sync…" }
        let name = serviceName(for: folder) ?? folder.lastPathComponent
        return library.lastSynced == nil ? "Syncing with \(name)…" : "Synced with \(name)"
    }

    private var icon: String {
        if library.syncError != nil { return "exclamationmark.icloud" }
        return library.syncFolder == nil ? "icloud" : "checkmark.icloud"
    }
}

private func serviceName(for folder: URL) -> String? {
    let path = folder.path
    if path.contains("/Mobile Documents/") { return "iCloud Drive" }
    if path.contains("/OneDrive") { return "OneDrive" }
    if path.contains("/Dropbox") { return "Dropbox" }
    // Other cloud services keep their folders here, and macOS can report those as cloud items too.
    if path.contains("/CloudStorage/") { return nil }

    // Desktop and Documents keep their normal paths when iCloud syncs them, so ask macOS.
    let hasAccess = folder.startAccessingSecurityScopedResource()
    defer {
        if hasAccess {
            folder.stopAccessingSecurityScopedResource()
        }
    }
    return FileManager.default.isUbiquitousItem(at: folder) ? "iCloud Drive" : nil
}
