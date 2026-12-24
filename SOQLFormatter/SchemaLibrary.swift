//
//  SchemaLibrary.swift
//  SOQLFormatter
//

import Foundation
import Observation

/// Owns the imported object and field names. They're stored on this Mac, then synced if a folder is set.
@Observable
final class SchemaLibrary {
    private(set) var orgs: [SchemaOrg] = []
    private(set) var message: String?
    private(set) var syncError: String?
    private(set) var isImporting = false

    /// Used for queries that don't have an org of their own.
    private var preferredOrgName: String? {
        didSet { UserDefaults.standard.set(preferredOrgName, forKey: Self.preferredKey) }
    }

    @ObservationIgnored private var removals: [OrgRemoval] = []
    @ObservationIgnored private var syncFolder: URL?
    @ObservationIgnored private var lastFileDate: Date?
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var needsAnotherSync = false

    private static let preferredKey = "selectedOrg"

    init() {
        preferredOrgName = UserDefaults.standard.string(forKey: Self.preferredKey)
        guard let url = Self.fileURL, let data = try? Data(contentsOf: url) else { return }
        if let document = try? JSONDecoder().decode(SchemaDocument.self, from: data) {
            removals = document.removals
            orgs = Self.sortedForDisplay(document.orgs)
        } else if let saved = try? JSONDecoder().decode([SchemaOrg].self, from: data) {
            // Written before fields could sync.
            orgs = Self.sortedForDisplay(saved)
        }
    }

    func org(for query: SavedQuery) -> SchemaOrg? {
        SchemaOrg.resolve(for: query, in: orgs, preferred: preferredOrgName)
    }

    // MARK: - Importing

    /// Adds the folder's objects to the org named after it. Objects exported again are replaced.
    func importObjects(from folder: URL) {
        guard !isImporting else { return }
        isImporting = true
        message = nil
        Task {
            let outcome = await Task.detached {
                Result { try SchemaImport.objects(in: folder) }
            }.value
            isImporting = false
            switch outcome {
            case .success(let result):
                add(result.objects, to: folder.lastPathComponent)
                if !result.failedFiles.isEmpty {
                    message = "Couldn't import: \(result.failedFiles.sorted().joined(separator: ", "))"
                }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
    }

    func remove(_ org: SchemaOrg) {
        removals.append(OrgRemoval(name: org.name, date: Date()))
        apply(SchemaDocument())
        sync()
    }

    private func add(_ objects: [SchemaObject], to orgName: String) {
        let now = Date()
        let imported = objects.map { object in
            var object = object
            object.imported = now
            return object
        }
        apply(SchemaDocument(orgs: [SchemaOrg(name: orgName, objects: imported, imported: now)]))
        if preferredOrgName == nil {
            preferredOrgName = orgName
        }
        sync()
    }

    /// Merges changes into the current orgs and saves the result.
    private func apply(_ changes: SchemaDocument) {
        let merged = SchemaSync.merge(document, changes)
        guard merged != SchemaSync.merge(document, SchemaDocument()) || merged.orgs.count != orgs.count else { return }
        removals = merged.removals
        orgs = Self.sortedForDisplay(merged.orgs)
        save()
    }

    private var document: SchemaDocument {
        SchemaDocument(orgs: orgs, removals: removals)
    }

    private static func sortedForDisplay(_ orgs: [SchemaOrg]) -> [SchemaOrg] {
        orgs
            .map { org in
                var org = org
                org.objects.sort { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
                return org
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func save() {
        do {
            guard let url = Self.fileURL else { throw CocoaError(.fileNoSuchFile) }
            try JSONEncoder().encode(document).write(to: url, options: .atomic)
        } catch {
            message = "The field names couldn't be saved: \(error.localizedDescription)"
        }
    }

    private static var fileURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Salesforce Fields.json")
    }

    // MARK: - Sync

    /// Uses the same folder as the saved queries. Nil turns field syncing off.
    func setSyncFolder(_ folder: URL?) {
        guard folder != syncFolder else { return }
        syncFolder = folder
        lastFileDate = nil
        syncError = nil
        sync()
    }

    /// With `onlyIfChanged`, the file is read only when its date has changed.
    func sync(onlyIfChanged: Bool = false) {
        guard let folder = syncFolder else { return }
        guard !isSyncing else {
            needsAnotherSync = needsAnotherSync || !onlyIfChanged
            return
        }
        isSyncing = true
        let local = document
        let lastDate = onlyIfChanged ? lastFileDate : nil

        Task {
            let outcome = await Task.detached {
                Result { try SchemaSync.exchange(local, in: folder, unlessUnchangedSince: lastDate) }
            }.value
            isSyncing = false

            // Ignore the result if the folder was changed while this was running.
            if syncFolder == folder {
                switch outcome {
                case .success(let result):
                    if let result {
                        lastFileDate = result.fileDate
                        apply(result.document)
                    }
                    syncError = nil
                case .failure(let error):
                    // Try the whole file again next time.
                    lastFileDate = nil
                    syncError = error.localizedDescription
                }
            } else {
                needsAnotherSync = true
            }

            if needsAnotherSync {
                needsAnotherSync = false
                sync()
            }
        }
    }
}
