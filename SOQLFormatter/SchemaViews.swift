//
//  SchemaViews.swift
//  SOQLFormatter
//

import SwiftUI
import AppKit

/// The Fields panel beside the template.
struct FieldsPanel: View {
    let schema: SchemaLibrary
    /// The query's org, or nil if it isn't imported on this Mac.
    let org: SchemaOrg?
    @Binding var orgName: String
    @Binding var template: String
    let newQuery: () -> Void

    @State private var search = ""
    @State private var showsOnlySelected = false

    var body: some View {
        let parsed = SOQLTemplate(template)

        VStack(spacing: 0) {
            if !schema.orgs.isEmpty {
                header(parsed)
                Divider()
                Group {
                    if org == nil {
                        missingOrg
                    } else if let org, let objectName = parsed.objectName, let object = org.object(objectName) {
                        fieldList(object, parsed, org)
                    } else if let org {
                        missingObject(parsed.objectName, org)
                    }
                }
                // Keeps the menus at the top and the button at the bottom, whatever is between them.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                Button("New Query from Object…", action: newQuery)
                    .padding(10)
            } else {
                ContentUnavailableView {
                    Label("No Field Names", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Export objects from the Salesforce CLI, then import the folder.")
                } actions: {
                    importButtons
                    if let message = schema.message {
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    private func header(_ parsed: SOQLTemplate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if schema.orgs.count > 1 || org == nil {
                OrgPicker(orgs: schema.orgs, selection: $orgName)
                    .help("The org this query is for")
            }
            if let org {
                objectPicker(parsed, org)
                TextField("Search fields", text: $search)
                    .textFieldStyle(.roundedBorder)
                Toggle("Only fields in this query", isOn: $showsOnlySelected)
                    .controlSize(.small)
            }
        }
        .padding(10)
    }

    /// Sets the object after FROM, which decides the fields listed below.
    private func objectPicker(_ parsed: SOQLTemplate, _ org: SchemaOrg) -> some View {
        let imported = parsed.objectName.flatMap { org.object($0) }
        return Picker("From", selection: Binding(
            get: { imported?.name ?? parsed.objectName ?? "" },
            set: { name in
                if let object = org.object(name) {
                    template = parsed.from(object)
                    search = ""
                }
            }
        )) {
            if imported == nil {
                if let name = parsed.objectName {
                    Text("\(name) (not imported)").tag(name)
                } else {
                    Text("Choose an object").tag("")
                }
            }
            ForEach(org.objects) { object in
                Text(object.label).tag(object.name)
            }
        }
        .help("The object to query")
    }

    private func fieldList(_ object: SchemaObject, _ parsed: SOQLTemplate, _ org: SchemaOrg) -> some View {
        let fields = object.fields.filter { matchesSearch($0) && (!showsOnlySelected || parsed.selects($0.name)) }
        let related = showsOnlySelected ? parsed.relatedFields(on: object, in: org).filter(matchesSearch) : []
        return List {
            Section(object.label) {
                ForEach(fields) { field in
                    fieldRow(field, parsed)
                }
            }
            if !related.isEmpty {
                Section("Related Objects") {
                    ForEach(related) { field in
                        fieldRow(field, parsed)
                    }
                }
            }
        }
        .overlay {
            if fields.isEmpty && related.isEmpty {
                Text(search.isEmpty ? "No fields selected" : "No matching fields")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func matchesSearch(_ field: SchemaField) -> Bool {
        search.isEmpty
            || field.label.localizedCaseInsensitiveContains(search)
            || field.name.localizedCaseInsensitiveContains(search)
    }

    private func fieldRow(_ field: SchemaField, _ parsed: SOQLTemplate) -> some View {
        let isSelected = parsed.selects(field.name)
        return Button {
            template = isSelected ? parsed.removing(field.name) : parsed.adding(field.name)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(field.label)
                    Text("\(field.name)  ·  \(field.type)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(field.name)
        .contextMenu {
            Button("Filter by This Field") {
                template = parsed.filtering(by: field.name)
            }
            .disabled(!canFilter(by: field, parsed))
            Button("Copy API Name") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(field.name, forType: .string)
            }
        }
    }

    /// The filter can belong to a subquery on another object, where this field wouldn't be valid.
    private func canFilter(by field: SchemaField, _ parsed: SOQLTemplate) -> Bool {
        guard field.filterable, let filterObject = parsed.filter?.objectName, let object = parsed.objectName else {
            return false
        }
        return filterObject.caseInsensitiveCompare(object) == .orderedSame
    }

    private var missingOrg: some View {
        ContentUnavailableView {
            Label(orgName.isEmpty ? "No Org" : orgName, systemImage: "questionmark.square.dashed")
        } description: {
            Text("This query's org hasn't been imported on this Mac. Import it, or choose another org above.")
        } actions: {
            Button("Import Folder…") { chooseSchemaFolder(for: schema) }
                .disabled(schema.isImporting)
        }
    }

    private func missingObject(_ name: String?, _ org: SchemaOrg) -> some View {
        ContentUnavailableView {
            Label(name ?? "No Object", systemImage: "questionmark.square.dashed")
        } description: {
            if let name {
                Text("\(name) hasn't been imported for \(org.name). Choose another object above, or import it.")
            } else {
                Text("Choose an object above to see its fields.")
            }
        } actions: {
            importButtons
        }
    }

    /// Stacked, because side by side they're wider than the panel.
    private var importButtons: some View {
        VStack(spacing: 8) {
            Button("Import Folder…") { chooseSchemaFolder(for: schema) }
                .disabled(schema.isImporting)
            TerminalCommandsButton()
        }
    }
}

/// Starts a query from an imported object.
struct NewObjectQueryView: View {
    let schema: SchemaLibrary
    let create: (_ name: String, _ template: String, _ orgName: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var orgName: String
    @State private var objectName = ""
    @State private var filterName = "Id"

    init(
        schema: SchemaLibrary,
        orgName: String?,
        create: @escaping (_ name: String, _ template: String, _ orgName: String) -> Void
    ) {
        self.schema = schema
        self.create = create
        _orgName = State(initialValue: orgName ?? schema.orgs.first?.name ?? "")
    }

    private var org: SchemaOrg? {
        schema.orgs.first { $0.name == orgName }
    }

    private var object: SchemaObject? {
        org?.object(objectName)
    }

    var body: some View {
        Form {
            if schema.orgs.count > 1 {
                OrgPicker(orgs: schema.orgs, selection: $orgName)
            }
            Picker("Object", selection: $objectName) {
                ForEach(org?.objects ?? []) { object in
                    Text("\(object.label) (\(object.name))").tag(object.name)
                }
            }
            Picker("Match values against", selection: $filterName) {
                ForEach((object?.fields ?? []).filter(\.filterable)) { field in
                    Text("\(field.label) (\(field.name))").tag(field.name)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: selectFirstObject)
        .onChange(of: orgName) { selectFirstObject() }
        .onChange(of: objectName) { filterName = "Id" }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create", action: finish)
                    .disabled(object?.field(filterName) == nil)
            }
        }
    }

    private func selectFirstObject() {
        if object == nil {
            objectName = org?.objects.first?.name ?? ""
        }
        filterName = "Id"
    }

    private func finish() {
        guard let object, let filter = object.field(filterName) else { return }
        create(
            "\(object.label) by \(filter.label)",
            SOQLTemplate.starter(object: object.name, filterField: filter.name, nameField: object.field("Name")?.name),
            orgName
        )
        dismiss()
    }
}

/// The Salesforce section of the Settings window.
struct SchemaSettingsSection: View {
    let schema: SchemaLibrary

    var body: some View {
        Section {
            ForEach(schema.orgs) { org in
                LabeledContent {
                    Button("Remove") { schema.remove(org) }
                } label: {
                    Text(org.name)
                    Text("\(org.objects.count) objects, imported \(org.imported.formatted(date: .abbreviated, time: .omitted))")
                }
            }
            if let message = schema.message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            if let error = schema.syncError {
                Label("Field names aren't syncing. \(error)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            Button("Import Folder…") { chooseSchemaFolder(for: schema) }
                .disabled(schema.isImporting)
        } header: {
            Text("Salesforce Field Names")
        } footer: {
            Text("Import a folder made by scripts/export-fields.sh. If sync is on, importing or removing an org here does the same on your other Macs.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct OrgPicker: View {
    let orgs: [SchemaOrg]
    @Binding var selection: String

    var body: some View {
        Picker("Org", selection: $selection) {
            if !orgs.contains(where: { $0.name == selection }) {
                Text(selection.isEmpty ? "Choose an org" : "\(selection) (not imported)").tag(selection)
            }
            ForEach(orgs) { org in
                Text(org.name).tag(org.name)
            }
        }
    }
}

func chooseSchemaFolder(for schema: SchemaLibrary) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.prompt = "Import"
    panel.message = "Choose the folder for one org, inside Salesforce Fields."
    if panel.runModal() == .OK, let folder = panel.url {
        schema.importObjects(from: folder)
    }
}
