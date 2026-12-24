//
//  SchemaLibrary.swift
//  SOQLFormatter
//

import Foundation
import Observation

/// Owns the imported object and field names. They're stored on this Mac only.
@Observable
final class SchemaLibrary {
    private(set) var orgs: [SchemaOrg] = []
    private(set) var message: String?
    private(set) var isImporting = false

    /// Used for queries that don't have an org of their own.
    private var preferredOrgName: String? {
        didSet { UserDefaults.standard.set(preferredOrgName, forKey: Self.preferredKey) }
    }

    func org(for query: SavedQuery) -> SchemaOrg? {
        SchemaOrg.resolve(for: query, in: orgs, preferred: preferredOrgName)
    }

    private static let preferredKey = "selectedOrg"

    init() {
        preferredOrgName = UserDefaults.standard.string(forKey: Self.preferredKey)
        if let url = Self.fileURL, let data = try? Data(contentsOf: url) {
            orgs = (try? JSONDecoder().decode([SchemaOrg].self, from: data)) ?? []
        }
    }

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
        orgs.removeAll { $0.name == org.name }
        save()
    }

    private func add(_ objects: [SchemaObject], to orgName: String) {
        let names = Set(objects.map(\.name))
        var org = orgs.first { $0.name == orgName } ?? SchemaOrg(name: orgName, objects: [], imported: Date())
        org.objects.removeAll { names.contains($0.name) }
        org.objects += objects
        org.objects.sort { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        org.imported = Date()

        orgs.removeAll { $0.name == orgName }
        orgs.append(org)
        orgs.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if preferredOrgName == nil {
            preferredOrgName = orgName
        }
        save()
    }

    private func save() {
        do {
            guard let url = Self.fileURL else { throw CocoaError(.fileNoSuchFile) }
            try JSONEncoder().encode(orgs).write(to: url, options: .atomic)
        } catch {
            message = "The field names couldn't be saved: \(error.localizedDescription)"
        }
    }

    private static var fileURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Salesforce Fields.json")
    }
}
