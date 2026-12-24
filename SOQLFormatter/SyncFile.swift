//
//  SyncFile.swift
//  SOQLFormatter
//

import Foundation

nonisolated protocol SyncableDocument: Codable, Equatable, Sendable {
    static var currentVersion: Int { get }
    var version: Int { get }
}

/// Reads, merges and writes one shared file in a folder that a cloud service keeps in sync.
nonisolated enum SyncFile {
    /// Writes `local` if there's no file yet. Otherwise merges the file's contents and writes back any
    /// difference. Can wait on a cloud download, so call it off the main thread.
    static func exchange<Document: SyncableDocument>(
        _ local: Document,
        named name: String,
        in folder: URL,
        merge: (Document) -> Document
    ) throws -> Document {
        let hasAccess = folder.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                folder.stopAccessingSecurityScopedResource()
            }
        }

        let file = folder.appendingPathComponent(name)
        var coordinationError: NSError?
        var outcome: Result<Document, Error>?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &coordinationError) { url in
            outcome = Result {
                guard let remote: Document = try read(url) else {
                    try write(local, to: url)
                    return local
                }
                let merged = merge(remote)
                if merged != remote {
                    try write(merged, to: url)
                }
                return merged
            }
        }
        if let coordinationError {
            throw coordinationError
        }
        guard let outcome else {
            throw CocoaError(.fileReadUnknown)
        }
        return try outcome.get()
    }

    static func modificationDate(of name: String, in folder: URL) -> Date? {
        let hasAccess = folder.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                folder.stopAccessingSecurityScopedResource()
            }
        }
        let path = folder.appendingPathComponent(name).path
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// Returns nil only when the file doesn't exist. An unreadable file throws, so it's never overwritten.
    private static func read<Document: SyncableDocument>(_ url: URL) throws -> Document? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
            throw QuerySyncError.unreadableFile
        }
        guard header.version <= Document.currentVersion else {
            throw QuerySyncError.newerVersion
        }
        guard let document = try? JSONDecoder().decode(Document.self, from: data) else {
            throw QuerySyncError.unreadableFile
        }
        return document
    }

    private static func write<Document: SyncableDocument>(_ document: Document, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(document).write(to: url, options: .atomic)
    }

    private struct Header: Decodable {
        let version: Int
    }
}
