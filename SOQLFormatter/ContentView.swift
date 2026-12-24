//
//  ContentView.swift
//  SOQLFormatter
//
//  Created by Andrew Mugford on 2025-11-04.
//

import SwiftUI
import AppKit

struct ContentView: View {
    let library: QueryLibrary
    let schema: SchemaLibrary

    @State private var selectedID: SavedQuery.ID?
    @State private var input = ""

    @State private var renamingID: SavedQuery.ID?
    @State private var isRenaming = false
    @State private var draftName = ""

    @State private var deletingID: SavedQuery.ID?
    @State private var isConfirmingDelete = false

    @State private var folderPrompt: FolderPrompt?
    @State private var isNamingFolder = false
    @State private var draftFolderName = ""

    /// Collapsed folder names, one per line. Kept on this Mac only.
    @AppStorage("collapsedFolders") private var collapsedFolders = ""

    @AppStorage("showsFields") private var showsFields = true
    @AppStorage("matchesPhoneFormats") private var matchesPhoneFormats = true
    @State private var isCreatingFromObject = false
    @State private var completion = EditorCompletion()
    @State private var isFindingMissing = false
    @State private var isShowingDeleted = false

    @State private var didCopy = false
    @State private var copyResetTask: Task<Void, Never>?

    var body: some View {
        let output = makeOutput()

        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 320)
        } detail: {
            detail(output)
                .navigationTitle(selectedQuery?.name ?? "SOQL Formatter")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        copyButton(output.built)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showsFields.toggle()
                        } label: {
                            Label("Fields", systemImage: "sidebar.trailing")
                        }
                        .help("Show or hide the field list")
                    }
                }
                .inspector(isPresented: $showsFields) {
                    FieldsPanel(schema: schema, org: currentOrg, orgName: orgName, template: template) {
                        isCreatingFromObject = true
                    }
                    .inspectorColumnWidth(min: 220, ideal: 260, max: 400)
                }
        }
        .frame(minWidth: 860, minHeight: 480)
        .onAppear {
            if selectedID == nil {
                selectedID = sidebarQueries.first?.id
            }
        }
        .onChange(of: queries) {
            // Sync can remove the selected query.
            if selectedQuery == nil {
                selectedID = sidebarQueries.first?.id
            }
        }
        .task {
            // Pick up changes from other devices while the app is open.
            while !Task.isCancelled {
                library.sync()
                schema.sync(onlyIfChanged: true)
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            library.sync()
            schema.sync()
        }
        .onChange(of: library.syncFolder, initial: true) {
            schema.setSyncFolder(library.syncFolder)
        }
        .sheet(isPresented: $isCreatingFromObject) {
            NewObjectQueryView(schema: schema, orgName: currentOrg?.name) { name, template, org in
                let folder = selectedQuery?.folder
                selectedID = library.add(named: name, template: template, in: folder, org: org)
                expand(folder)
            }
        }
        .sheet(isPresented: $isFindingMissing) {
            missingValues(output)
        }
        .sheet(isPresented: $isShowingDeleted) {
            RecentlyDeletedView(library: library) { query in
                expand(query.folder)
                selectedID = query.id
            }
        }
        .alert("Name This Query", isPresented: $isRenaming) {
            TextField("Name", text: $draftName)
            Button("Save", action: finishRenaming)
            Button("Cancel", role: .cancel) { }
        }
        .alert(folderPrompt?.title ?? "", isPresented: $isNamingFolder) {
            TextField("Folder name", text: $draftFolderName)
            Button("Save", action: finishNamingFolder)
            Button("Cancel", role: .cancel) { }
        }
        .confirmationDialog(
            "Delete \"\(name(of: deletingID))\"?",
            isPresented: $isConfirmingDelete
        ) {
            Button("Delete", role: .destructive, action: deleteQuery)
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("You can restore it from Recently Deleted for \(DeletedQuery.daysKept) days.")
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $selectedID) {
            Section("Saved Queries") {
                ForEach(queries.filter { $0.folder == nil }) { query in
                    queryRow(query)
                }
                ForEach(QueryFolders.names(in: queries), id: \.self) { folder in
                    DisclosureGroup(isExpanded: isExpanded(folder)) {
                        ForEach(queries.filter { $0.folder == folder }) { query in
                            queryRow(query)
                        }
                    } label: {
                        folderRow(folder)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                if !library.recentlyDeleted.isEmpty {
                    Button {
                        isShowingDeleted = true
                    } label: {
                        Label("Recently Deleted", systemImage: "trash")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding([.top, .horizontal], 12)
                }
                SyncStatusView(library: library)
            }
        }
        .onDeleteCommand {
            if let selectedID {
                startDeleting(selectedID)
            }
        }
        .toolbar {
            ToolbarItem {
                Button(action: addQuery) {
                    Label("New Query", systemImage: "plus")
                }
                .keyboardShortcut("n")
                .help("New query (⌘N)")
            }
        }
    }

    private func queryRow(_ query: SavedQuery) -> some View {
        Text(query.name)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .tag(query.id)
            .draggable(query.id.uuidString)
            .dropDestination(for: String.self) { items, _ in
                drop(items, into: query.folder)
            } isTargeted: { _ in }
            .contextMenu {
                Button("Rename…") { startRenaming(query.id) }
                Button("Duplicate") { duplicate(query) }
                Menu("Move to Folder") {
                    ForEach(QueryFolders.names(in: queries).filter { $0 != query.folder }, id: \.self) { folder in
                        Button(folder) { move(query.id, to: folder) }
                    }
                    Divider()
                    Button("New Folder…") { startNamingFolder(.create(query.id)) }
                }
                if query.folder != nil {
                    Button("Remove from Folder") { move(query.id, to: nil) }
                }
                Divider()
                Button("Delete…", role: .destructive) { startDeleting(query.id) }
            }
    }

    private func folderRow(_ folder: String) -> some View {
        Label(folder, systemImage: "folder")
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in
                drop(items, into: folder)
            } isTargeted: { _ in }
            .contextMenu {
                Button("New Query in Folder") { addQuery(in: folder) }
                Button("Rename Folder…") { startNamingFolder(.rename(folder)) }
                Divider()
                Button("Remove Folder, Keep Queries") { library.removeFolder(folder) }
            }
    }

    // MARK: - Detail

    @ViewBuilder
    private func detail(_ output: Output) -> some View {
        if selectedQuery == nil {
            ContentUnavailableView {
                Label("No Query Selected", systemImage: "doc.text.magnifyingglass")
            } description: {
                Text("Select a saved query or create a new one.")
            } actions: {
                Button("New Query", action: addQuery)
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                templatePane
                    // Keeps the suggestions above the panes below.
                    .zIndex(1)
                HStack(alignment: .top, spacing: 16) {
                    valuesPane(output)
                    resultPane(output)
                }
                statusLine(output)
            }
            .padding(20)
        }
    }

    private var templatePane: some View {
        let problems = templateProblems()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                paneTitle("Template")
                Spacer()
                if !template.wrappedValue.contains(QueryBuilder.placeholder) {
                    Button("Insert \(QueryBuilder.placeholder)") {
                        template.wrappedValue = SOQLTemplate(template.wrappedValue).addingPlaceholder()
                    }
                    .controlSize(.small)
                    .help("Add the place where your values go")
                }
                Button("Tidy Layout") {
                    template.wrappedValue = SOQLTemplate(template.wrappedValue).tidied()
                }
                .controlSize(.small)
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .help("Put each part of the query on its own line (⇧⌘L)")
            }
            SOQLEditor(text: template, label: "Template", completion: completion, org: currentOrg)
                .editorStyle()
                .id(selectedID)
                .frame(minHeight: 80, idealHeight: 110, maxHeight: 160)
                .overlay(alignment: .topLeading) {
                    CompletionList(completion: completion)
                        .padding(editorPadding)
                }
                .zIndex(1)
                .onChange(of: selectedID) { completion.hide() }
            ForEach(problems.prefix(3), id: \.message) { problem in
                Label(problem.message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
            if let suggestion = SOQLSuggestion(text: template.wrappedValue, problems: problems) {
                SuggestionView(suggestion: suggestion) {
                    template.wrappedValue = suggestion.fixedText
                }
            }
        }
    }

    /// Warnings only. The query can still be copied, in case the check is wrong.
    private func templateProblems() -> [SOQLProblem] {
        let parsed = SOQLTemplate(template.wrappedValue)
        return SOQLChecker.problems(in: parsed) + parsed.fieldProblems(in: currentOrg)
    }

    private func valuesPane(_ output: Output) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                paneTitle("Values")
                Spacer()
                if !input.isEmpty {
                    Button("Clear") { input = "" }
                        .controlSize(.small)
                }
            }
            .frame(height: 20)
            TextEditor(text: $input)
                .editorStyle()
                .overlay(alignment: .topLeading) {
                    if input.isEmpty {
                        hint("Paste IDs, emails or names, one per line or separated by commas.")
                    }
                }
                .accessibilityLabel("Values")
            if output.usesPhoneFormats {
                Toggle("Match other phone formats", isOn: $matchesPhoneFormats)
                    .controlSize(.small)
                    .help("Also looks for each number written other ways, such as (416) 555-1234 and 416-555-1234")
            }
            ForEach(output.valueProblems, id: \.message) { problem in
                HStack(alignment: .firstTextBaseline) {
                    Label(problem.message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        // A limit, not fixedSize: that makes the window's minimum height enormous.
                        .lineLimit(3)
                        .help(problem.message)
                    if let remaining = problem.remaining {
                        Spacer(minLength: 0)
                        Button("Remove") { input = remaining.joined(separator: "\n") }
                            .controlSize(.small)
                    }
                }
                .font(.callout)
            }
        }
    }

    private func resultPane(_ output: Output) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                paneTitle("Result")
                Spacer()
                Button("Find Missing…") { isFindingMissing = true }
                    .controlSize(.small)
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .help("See which values Salesforce didn't return (⇧⌘M)")
                    .disabled(output.built?.values.isEmpty ?? true)
            }
            .frame(height: 20)
            SOQLEditor(text: .constant(output.built?.query ?? ""), label: "Result", isEditable: false)
                .editorStyle()
                .overlay(alignment: .topLeading) {
                    if let message = output.message {
                        hint(message)
                    }
                }
        }
    }

    @ViewBuilder
    private func statusLine(_ output: Output) -> some View {
        Group {
            if let built = output.built {
                if built.query.count > QueryBuilder.maximumLength {
                    Label(
                        "\(built.query.count.formatted()) characters is over Salesforce's limit of \(QueryBuilder.maximumLength.formatted()). Use fewer values.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                } else {
                    Text(summary(of: built))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(" ")
            }
        }
        .font(.callout)
        .lineLimit(1)
    }

    private func copyButton(_ built: BuiltQuery?) -> some View {
        Button {
            if let built {
                copy(built.query)
            }
        } label: {
            Label(didCopy ? "Copied" : "Copy Query", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut("c", modifiers: [.command, .shift])
        .help("Copy the result (⇧⌘C)")
        .disabled(built == nil)
    }

    private func paneTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .padding(12)
            .allowsHitTesting(false)
    }

    private func missingValues(_ output: Output) -> some View {
        let parsed = SOQLTemplate(template.wrappedValue)
        let fieldName = parsed.filter?.fieldName
        return MissingValuesView(
            values: output.built?.values ?? [],
            style: parsed.valueStyle(in: currentOrg),
            fieldName: fieldName,
            isFieldSelected: fieldName.map { parsed.selects($0) } ?? true
        )
    }

    // MARK: - Output

    private struct Output {
        var built: BuiltQuery?
        var message: String?
        var valueProblems: [ValueProblem] = []
        /// Whether the values are a list of phone numbers, so other formats can be added.
        var usesPhoneFormats = false
    }

    private func makeOutput() -> Output {
        guard let selectedQuery else { return Output() }
        let parsed = SOQLTemplate(selectedQuery.query)
        let style = parsed.valueStyle(in: currentOrg)
        let usesPhoneFormats = style == .phone && parsed.filter?.isList == true
        do {
            let built = try QueryBuilder.build(
                template: selectedQuery.query,
                input: input,
                style: style,
                matchesPhoneFormats: usesPhoneFormats && matchesPhoneFormats
            )
            let problems = ValueChecker.problems(in: built.values, for: parsed, org: currentOrg)
            return Output(built: built, valueProblems: problems, usesPhoneFormats: usesPhoneFormats)
        } catch {
            return Output(message: error.localizedDescription, usesPhoneFormats: usesPhoneFormats)
        }
    }

    private func summary(of built: BuiltQuery) -> String {
        var parts: [String] = []
        if built.valueCount > 0 {
            parts.append("\(built.valueCount.formatted()) \(built.valueCount == 1 ? "value" : "values")")
        }
        if built.duplicateCount > 0 {
            parts.append("\(built.duplicateCount.formatted()) \(built.duplicateCount == 1 ? "duplicate" : "duplicates") removed")
        }
        parts.append("\(built.query.count.formatted()) characters")
        return parts.joined(separator: "  ·  ")
    }

    private func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        didCopy = true
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled {
                didCopy = false
            }
        }
    }

    // MARK: - Saved queries

    private var queries: [SavedQuery] {
        library.queries
    }

    private var selectedQuery: SavedQuery? {
        queries.first { $0.id == selectedID }
    }

    private var currentOrg: SchemaOrg? {
        guard let selectedQuery else { return schema.orgs.first }
        return schema.org(for: selectedQuery)
    }

    /// Choosing an org saves it with the selected query only.
    private var orgName: Binding<String> {
        let id = selectedID
        return Binding(
            get: { selectedQuery?.org ?? currentOrg?.name ?? "" },
            set: { newValue in
                if let id {
                    library.setOrg(newValue, for: id)
                }
            }
        )
    }

    /// Edits go straight into the selected query, which is then autosaved.
    private var template: Binding<String> {
        let id = selectedID
        return Binding(
            get: { queries.first { $0.id == id }?.query ?? "" },
            set: { newValue in
                if let id {
                    library.update(id, query: newValue)
                }
            }
        )
    }

    private func name(of id: SavedQuery.ID?) -> String {
        queries.first { $0.id == id }?.name ?? ""
    }

    /// The New Query button adds to the folder of the selected query.
    private func addQuery() {
        addQuery(in: selectedQuery?.folder)
    }

    private func addQuery(in folder: String?) {
        let id = library.add(in: folder, org: selectedQuery?.org ?? currentOrg?.name)
        expand(folder)
        selectedID = id
        startRenaming(id)
    }

    private func duplicate(_ query: SavedQuery) {
        selectedID = library.duplicate(query)
    }

    private func startRenaming(_ id: SavedQuery.ID) {
        renamingID = id
        draftName = name(of: id)
        isRenaming = true
    }

    private func finishRenaming() {
        let newName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !newName.isEmpty, let renamingID {
            library.rename(renamingID, to: newName)
        }
    }

    private func startDeleting(_ id: SavedQuery.ID) {
        deletingID = id
        isConfirmingDelete = true
    }

    private func deleteQuery() {
        guard let deletingID, let index = sidebarQueries.firstIndex(where: { $0.id == deletingID }) else { return }
        let wasSelected = deletingID == selectedID
        library.delete(deletingID)
        if wasSelected {
            let remaining = sidebarQueries
            selectedID = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
        }
    }

    // MARK: - Folders

    private enum FolderPrompt {
        case create(SavedQuery.ID)
        case rename(String)

        var title: String {
            switch self {
            case .create: "New Folder"
            case .rename: "Rename Folder"
            }
        }
    }

    private var sidebarQueries: [SavedQuery] {
        QueryFolders.sidebarOrder(queries)
    }

    private func startNamingFolder(_ prompt: FolderPrompt) {
        folderPrompt = prompt
        if case .rename(let folder) = prompt {
            draftFolderName = folder
        } else {
            draftFolderName = ""
        }
        isNamingFolder = true
    }

    private func finishNamingFolder() {
        switch folderPrompt {
        case .create(let id):
            if let name = QueryFolders.resolve(draftFolderName, in: queries) {
                move(id, to: name)
            }
        case .rename(let folder):
            // Leave this folder out, so changing only the case of its name works.
            let others = queries.filter { $0.folder != folder }
            if let name = QueryFolders.resolve(draftFolderName, in: others) {
                library.renameFolder(folder, to: name)
            }
        case nil:
            break
        }
    }

    private func move(_ id: SavedQuery.ID, to folder: String?) {
        library.move(id, to: folder)
        expand(folder)
    }

    private func drop(_ items: [String], into folder: String?) -> Bool {
        let ids = items.compactMap(UUID.init(uuidString:)).filter { id in
            queries.contains { $0.id == id }
        }
        for id in ids {
            move(id, to: folder)
        }
        return !ids.isEmpty
    }

    private func isExpanded(_ folder: String) -> Binding<Bool> {
        Binding(
            get: { !collapsedFolders.components(separatedBy: "\n").contains(folder) },
            set: { expanded in
                var names = collapsedFolders.components(separatedBy: "\n").filter { !$0.isEmpty && $0 != folder }
                if !expanded {
                    names.append(folder)
                }
                collapsedFolders = names.joined(separator: "\n")
            }
        )
    }

    private func expand(_ folder: String?) {
        if let folder {
            isExpanded(folder).wrappedValue = true
        }
    }
}

private let editorPadding: CGFloat = 8

extension View {
    /// Shared look for the text areas.
    func editorStyle() -> some View {
        self
            .font(.system(.body, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(editorPadding)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color(nsColor: .separatorColor))
            }
    }
}

#Preview {
    ContentView(library: QueryLibrary(), schema: SchemaLibrary())
}
