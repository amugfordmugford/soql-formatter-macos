//
//  QuerySync.swift
//  SOQLFormatter
//

import Foundation

/// The contents of the sync file.
nonisolated struct SyncDocument: SyncableDocument {
    /// Version 2 added folders and version 3 added orgs. Earlier builds refuse the file
    /// instead of dropping them.
    static let currentVersion = 3

    var version = SyncDocument.currentVersion
    var queries: [SavedQuery] = []
    var deletions: [DeletedQuery] = []
}

nonisolated enum QuerySyncError: LocalizedError, Equatable {
    case unreadableFile
    case newerVersion

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "The sync file can't be read. It hasn't been changed."
        case .newerVersion:
            return "The sync file was made by a newer version of SOQL Formatter. Update this app to sync."
        }
    }
}

/// Merges saved queries through one file in a folder that a cloud service keeps in sync.
nonisolated enum QuerySync {
    static let fileName = "SOQL Formatter Queries.json"

    /// Combines two documents. The latest change to each query wins, and a deletion
    /// wins over any earlier edit. The order of `first` is kept.
    static func merge(_ first: SyncDocument, _ second: SyncDocument) -> SyncDocument {
        var deletionDates: [UUID: Date] = [:]
        for deletion in first.deletions + second.deletions {
            deletionDates[deletion.id] = max(deletion.date, deletionDates[deletion.id] ?? .distantPast)
        }

        var queries: [SavedQuery] = []
        var positions: [UUID: Int] = [:]
        for query in first.queries + second.queries {
            if let position = positions[query.id] {
                if modifiedDate(query) > modifiedDate(queries[position]) {
                    queries[position] = query
                }
            } else {
                positions[query.id] = queries.count
                queries.append(query)
            }
        }
        queries.removeAll { query in
            guard let deleted = deletionDates[query.id] else { return false }
            return deleted >= modifiedDate(query)
        }

        let deletions = deletionDates
            .map { DeletedQuery(id: $0.key, date: $0.value) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        return SyncDocument(queries: queries, deletions: deletions)
    }

    /// Drops queries that already exist in `other` under a different ID. Used when a device
    /// first joins, so the starter queries don't appear twice.
    static func removingCopies(from document: SyncDocument, of other: SyncDocument) -> SyncDocument {
        var result = document
        result.queries.removeAll { query in
            other.queries.contains {
                $0.id != query.id && $0.name == query.name && isSameQuery($0.query, query.query)
            }
        }
        return result
    }

    /// Merges `local` with the sync file and returns the result. Call it off the main thread.
    static func exchange(_ local: SyncDocument, in folder: URL, isFirstSync: Bool) throws -> SyncDocument {
        try SyncFile.exchange(local, named: fileName, in: folder) { remote in
            // Starting from the file's order means an unchanged file is never rewritten.
            merge(remote, isFirstSync ? removingCopies(from: local, of: remote) : local)
        }
    }

    // MARK: - Helpers

    /// Ignores spacing, because earlier versions wrote the starter queries on one line.
    private static func isSameQuery(_ first: String, _ second: String) -> Bool {
        first.split(whereSeparator: \.isWhitespace) == second.split(whereSeparator: \.isWhitespace)
    }

    private static func modifiedDate(_ query: SavedQuery) -> Date {
        query.modified ?? .distantPast
    }
}
