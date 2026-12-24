//
//  TerminalCommandsView.swift
//  SOQLFormatter
//

import SwiftUI
import AppKit

/// The Terminal Commands window, opened from the Help menu.
struct TerminalCommandsView: View {
    static let windowID = "terminal-commands"

    let schema: SchemaLibrary

    @State private var orgName = ""
    /// Where the project is on this Mac. It can differ between Macs, so it isn't synced.
    @AppStorage("projectFolder") private var projectFolder = TerminalCommands.defaultFolder

    private var org: SchemaOrg? {
        schema.orgs.first { $0.name == orgName } ?? schema.orgs.first
    }

    var body: some View {
        let alias = org?.name ?? "my-org"

        Form {
            Section {
                LabeledContent {
                    Button("Choose…", action: chooseProjectFolder)
                } label: {
                    Text("Project folder on this Mac")
                    Text((projectFolder as NSString).abbreviatingWithTildeInPath)
                }
            } footer: {
                Text("The commands below run in this folder. Choose the soql-formatter-macos folder you cloned from GitHub, and keep it outside iCloud Drive. It's separate from the sync folder in Settings.")
                    .foregroundStyle(.secondary)
            }

            Section {
                if schema.orgs.count > 1 {
                    Picker("Org", selection: Binding(get: { org?.name ?? "" }, set: { orgName = $0 })) {
                        ForEach(schema.orgs) { org in
                            Text(org.name).tag(org.name)
                        }
                    }
                }
                if let org, !org.objects.isEmpty {
                    CommandRow(
                        title: "Get new fields",
                        detail: "Exports every object you've already imported for \(org.name) again.",
                        command: TerminalCommands.export(org.objects.map(\.name), org: org.name, folder: projectFolder)
                    )
                }
                CommandRow(
                    title: "Add objects",
                    detail: "Replace the names at the end with the API names of the objects you want, separated by spaces.",
                    command: TerminalCommands.export(["Contact", "My_Object__c"], org: alias, folder: projectFolder)
                )
                LabeledContent {
                    Button("Import Folder…") { chooseSchemaFolder(for: schema) }
                        .disabled(schema.isImporting)
                } label: {
                    Text("Then import the folder")
                    Text("Choose the org's folder in Downloads › Salesforce Fields. New objects are added and existing ones are updated.")
                }
                if let message = schema.message {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Salesforce Objects and Fields")
            }

            Section("If You Need Them") {
                CommandRow(
                    title: "Find an object's API name",
                    detail: "Lists every object in the org.",
                    command: TerminalCommands.listObjects(org: alias)
                )
                CommandRow(
                    title: "See your orgs",
                    detail: "Shows each org's alias and whether you're still logged in.",
                    command: TerminalCommands.listOrgs
                )
                CommandRow(
                    title: "Log in again",
                    detail: "Opens Salesforce in your browser.",
                    command: TerminalCommands.logIn(org: alias)
                )
            }

            Section {
                CommandRow(
                    title: "Before you start",
                    detail: "Gets the latest code from GitHub.",
                    command: TerminalCommands.getLatestCode(folder: projectFolder)
                )
                CommandRow(
                    title: "When you finish",
                    detail: "Saves your changes and sends them to GitHub, so your other Mac can get them. Replace the description first.",
                    command: TerminalCommands.saveChanges(folder: projectFolder)
                )
            } header: {
                Text("Change the App's Code")
            } footer: {
                Text("If GitHub refuses the push because it has newer code, run the first command, then git push.")
                    .foregroundStyle(.secondary)
            }

            Section {
                CommandRow(
                    title: "Create the zip",
                    detail: "Builds the app for Intel and Apple silicon, then saves SOQLFormatter.zip in iCloud Drive.",
                    command: TerminalCommands.createZip(folder: projectFolder)
                )
            } header: {
                Text("Install on Another Mac")
            } footer: {
                Text("""
                On the other Mac, quit SOQL Formatter and wait for the zip to finish downloading. Hold Option and drag \
                it to Downloads, open it there, then move the app to Applications and choose Replace. If macOS blocks \
                the app, use System Settings › Privacy & Security › Open Anyway.
                """)
                .foregroundStyle(.secondary)
            }

            Section("About This Copy") {
                LabeledContent("Version", value: AppVersion.number)
                if let date = AppVersion.buildDate {
                    LabeledContent("Built", value: date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 360)
    }

    private func chooseProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose the soql-formatter-macos folder on this Mac."
        if panel.runModal() == .OK, let folder = panel.url {
            projectFolder = folder.path
        }
    }
}

/// Identifies this copy of the app, so you can check that each Mac has the same one.
private enum AppVersion {
    static var number: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }

    /// When the app was built. Copying and unzipping the app keep this date.
    static var buildDate: Date? {
        let values = try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate
    }
}

/// Opens the Terminal Commands window.
struct TerminalCommandsButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Terminal Commands") { openWindow(id: TerminalCommandsView.windowID) }
    }
}

private struct CommandRow: View {
    let title: String
    let detail: String
    let command: String

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(copied ? "Copied" : "Copy", action: copy)
                    .accessibilityLabel(copied ? "Copied" : "Copy command: \(title)")
            }
            Text(command)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        }
        .onChange(of: command) { copied = false }
        .task(id: copied) {
            guard copied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            copied = false
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(command, forType: .string)
    }
}
