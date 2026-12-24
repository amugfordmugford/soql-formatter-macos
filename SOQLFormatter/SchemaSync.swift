//
//  SchemaSync.swift
//  SOQLFormatter
//

import Foundation

/// Records that an org was removed, so that sync doesn't bring it back from another Mac.
nonisolated struct OrgRemoval: Codable, Equatable {
    let name: String
    var date: Date
}

/// The imported orgs, as stored on this Mac and in the sync folder.
nonisolated struct SchemaDocument: SyncableDocument {
    static let currentVersion = 1

    var version = SchemaDocument.currentVersion
    var orgs: [SchemaOrg] = []
    var removals: [OrgRemoval] = []
}

nonisolated enum SchemaSync {
    static let fileName = "SOQL Formatter Fields.json"

    /// Keeps the newest import of each object. Removing an org drops everything imported before then.
    /// The order depends only on names, so every Mac writes the same file.
    static func merge(_ first: SchemaDocument, _ second: SchemaDocument) -> SchemaDocument {
        var removed: [String: Date] = [:]
        for removal in first.removals + second.removals {
            removed[removal.name] = max(removal.date, removed[removal.name] ?? .distantPast)
        }

        var objects: [String: [String: SchemaObject]] = [:]
        for org in first.orgs + second.orgs {
            for var object in org.objects {
                let date = object.imported ?? org.imported
                object.imported = date
                if let removal = removed[org.name], removal >= date { continue }
                if let existing = objects[org.name]?[object.name], (existing.imported ?? .distantPast) >= date { continue }
                objects[org.name, default: [:]][object.name] = object
            }
        }

        let orgs = objects.keys.sorted().map { name in
            let sorted = (objects[name] ?? [:]).values.sorted { $0.name < $1.name }
            return SchemaOrg(name: name, objects: sorted, imported: sorted.compactMap(\.imported).max() ?? .distantPast)
        }
        let removals = removed.keys.sorted().map { OrgRemoval(name: $0, date: removed[$0] ?? .distantPast) }
        return SchemaDocument(orgs: orgs, removals: removals)
    }

    struct Outcome {
        let document: SchemaDocument
        let fileDate: Date?
    }

    /// Returns nil when the file hasn't changed since `lastDate`. The file can be large, so it isn't
    /// read again without a reason.
    static func exchange(_ local: SchemaDocument, in folder: URL, unlessUnchangedSince lastDate: Date?) throws -> Outcome? {
        if let lastDate, SyncFile.modificationDate(of: fileName, in: folder) == lastDate {
            return nil
        }
        let document = try SyncFile.exchange(merge(local, SchemaDocument()), named: fileName, in: folder) { remote in
            merge(remote, local)
        }
        return Outcome(document: document, fileDate: SyncFile.modificationDate(of: fileName, in: folder))
    }
}
