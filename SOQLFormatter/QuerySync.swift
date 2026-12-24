//
//  QuerySync.swift
//  SOQLFormatter
//

import Foundation

/// The contents of the sync file.
nonisolated struct SyncDocument: Codable, Equatable {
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

    /// Reads the sync file, merges it with `local`, writes back any difference and returns the result.
    /// Can wait on a cloud download, so call it off the main thread.
    static func exchange(_ local: SyncDocument, in folder: URL, isFirstSync: Bool) throws -> SyncDocument {
        let hasAccess = folder.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                folder.stopAccessingSecurityScopedResource()
            }
        }

        let file = folder.appendingPathComponent(fileName)
        var coordinationError: NSError?
        var outcome: Result<SyncDocument, Error>?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &coordinationError) { url in
            outcome = Result { try mergeFile(at: url, with: local, isFirstSync: isFirstSync) }
        }
        if let coordinationError {
            throw coordinationError
        }
        guard let outcome else {
            throw CocoaError(.fileReadUnknown)
        }
        return try outcome.get()
    }

    // MARK: - Helpers

    /// Ignores spacing, because earlier versions wrote the starter queries on one line.
    private static func isSameQuery(_ first: String, _ second: String) -> Bool {
        first.split(whereSeparator: \.isWhitespace) == second.split(whereSeparator: \.isWhitespace)
    }

    private static func mergeFile(at url: URL, with local: SyncDocument, isFirstSync: Bool) throws -> SyncDocument {
        guard let remote = try read(url) else {
            try write(local, to: url)
            return local
        }
        let additions = isFirstSync ? removingCopies(from: local, of: remote) : local
        // Starting from the file's order means an unchanged file is never rewritten.
        let merged = merge(remote, additions)
        if merged != remote {
            try write(merged, to: url)
        }
        return merged
    }

    /// Returns nil only when the file doesn't exist. An unreadable file throws, so it's never overwritten.
    private static func read(_ url: URL) throws -> SyncDocument? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        struct Header: Decodable {
            let version: Int
        }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
            throw QuerySyncError.unreadableFile
        }
        guard header.version <= SyncDocument.currentVersion else {
            throw QuerySyncError.newerVersion
        }
        guard let document = try? JSONDecoder().decode(SyncDocument.self, from: data) else {
            throw QuerySyncError.unreadableFile
        }
        return document
    }

    private static func write(_ document: SyncDocument, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(document).write(to: url, options: .atomic)
    }

    private static func modifiedDate(_ query: SavedQuery) -> Date {
        query.modified ?? .distantPast
    }
}
