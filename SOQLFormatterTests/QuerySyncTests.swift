//
//  QuerySyncTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class QuerySyncTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func query(_ name: String, id: UUID = UUID(), at time: TimeInterval? = nil) -> SavedQuery {
        SavedQuery(id: id, name: name, query: "SELECT Id FROM Lead", modified: time.map(Date.init(timeIntervalSince1970:)))
    }

    private func deletion(_ id: UUID, at time: TimeInterval) -> DeletedQuery {
        DeletedQuery(id: id, date: Date(timeIntervalSince1970: time))
    }

    func testLatestEditWins() {
        let id = UUID()
        let old = SyncDocument(queries: [query("Old", id: id, at: 1)])
        let new = SyncDocument(queries: [query("New", id: id, at: 2)])
        XCTAssertEqual(QuerySync.merge(old, new).queries.map(\.name), ["New"])
        XCTAssertEqual(QuerySync.merge(new, old).queries.map(\.name), ["New"])
    }

    func testEditBeatsQueryFromEarlierVersion() {
        let id = UUID()
        let old = SyncDocument(queries: [query("Old", id: id)])
        let new = SyncDocument(queries: [query("New", id: id, at: 1)])
        XCTAssertEqual(QuerySync.merge(old, new).queries.map(\.name), ["New"])
    }

    func testDeletedQueryStaysDeleted() {
        let id = UUID()
        let stale = SyncDocument(queries: [query("Gone", id: id, at: 1)])
        let deleted = SyncDocument(deletions: [deletion(id, at: 2)])
        XCTAssertTrue(QuerySync.merge(stale, deleted).queries.isEmpty)
        XCTAssertTrue(QuerySync.merge(deleted, stale).queries.isEmpty)
    }

    func testEditAfterDeletionKeepsQuery() {
        let id = UUID()
        let edited = SyncDocument(queries: [query("Kept", id: id, at: 3)])
        let deleted = SyncDocument(deletions: [deletion(id, at: 2)])
        XCTAssertEqual(QuerySync.merge(edited, deleted).queries.map(\.name), ["Kept"])
    }

    func testDeletedQueryCanBeRestoredOnAnotherMac() throws {
        let id = UUID()
        let now = Date()
        let gone = query("Gone", id: id, at: 1)
        let deleted = SyncDocument(deletions: [DeletedQuery(id: id, date: now, query: gone)])
        _ = try QuerySync.exchange(deleted, in: folder, isFirstSync: false)
        let other = try QuerySync.exchange(SyncDocument(queries: [gone]), in: folder, isFirstSync: false)
        XCTAssertTrue(other.queries.isEmpty)
        XCTAssertEqual(other.deletions.first?.query, gone)

        var restored = gone
        restored.modified = now.addingTimeInterval(1)
        let back = SyncDocument(queries: [restored], deletions: [DeletedQuery(id: id, date: now)])
        _ = try QuerySync.exchange(back, in: folder, isFirstSync: false)
        let first = try QuerySync.exchange(deleted, in: folder, isFirstSync: false)
        XCTAssertEqual(first.queries, [restored])
        XCTAssertNil(first.deletions.first?.query)
    }

    func testDeletingForGoodReachesOtherMacs() {
        let id = UUID()
        let now = Date()
        let kept = SyncDocument(deletions: [DeletedQuery(id: id, date: now, query: query("Gone", id: id, at: 1))])
        let removed = SyncDocument(deletions: [DeletedQuery(id: id, date: now.addingTimeInterval(1))])
        XCTAssertEqual(QuerySync.merge(kept, removed), removed)
        XCTAssertEqual(QuerySync.merge(removed, kept), removed)
    }

    func testDeletedQueryIsForgottenAfterThirtyDays() {
        let id = UUID()
        let deleted = SyncDocument(deletions: [DeletedQuery(id: id, date: Date(), query: query("Gone", id: id, at: 1))])
        let later = Date().addingTimeInterval(31 * 86_400)
        XCTAssertNotNil(QuerySync.merge(deleted, deleted).deletions.first?.query)
        XCTAssertEqual(QuerySync.merge(deleted, deleted, now: later).deletions.map(\.id), [id])
        XCTAssertNil(QuerySync.merge(deleted, deleted, now: later).deletions.first?.query)
    }

    func testTwoDevicesEndUpWithTheSameQueries() throws {
        let deviceA = SyncDocument(queries: [query("A", at: 1)])
        let deviceB = SyncDocument(queries: [query("B", at: 1)])
        _ = try QuerySync.exchange(deviceA, in: folder, isFirstSync: true)
        let onB = try QuerySync.exchange(deviceB, in: folder, isFirstSync: true)
        let onA = try QuerySync.exchange(deviceA, in: folder, isFirstSync: false)
        XCTAssertEqual(onB.queries.map(\.name), ["A", "B"])
        XCTAssertEqual(onA, onB)
    }

    func testFirstSyncSkipsIdenticalQueries() throws {
        _ = try QuerySync.exchange(SyncDocument(queries: [query("Starter")]), in: folder, isFirstSync: true)
        let joined = try QuerySync.exchange(SyncDocument(queries: [query("Starter")]), in: folder, isFirstSync: true)
        XCTAssertEqual(joined.queries.count, 1)
    }

    func testFolderAndOrgReachOtherDevice() throws {
        let id = UUID()
        let before = query("A", id: id, at: 1)
        var moved = query("A", id: id, at: 2)
        moved.folder = "Donors"
        moved.org = "FoundationProd"
        _ = try QuerySync.exchange(SyncDocument(queries: [moved]), in: folder, isFirstSync: true)
        let other = try QuerySync.exchange(SyncDocument(queries: [before]), in: folder, isFirstSync: false)
        XCTAssertEqual(other.queries, [moved])
    }

    func testReadsFileFromBeforeFolders() throws {
        let file = folder.appendingPathComponent(QuerySync.fileName)
        let json = #"{"version":1,"deletions":[],"queries":[{"id":"7BB57BDF-E5E2-41F7-9903-0178FD862402","name":"Old","query":"SELECT Id FROM Lead","modified":1}]}"#
        try Data(json.utf8).write(to: file)
        let result = try QuerySync.exchange(SyncDocument(), in: folder, isFirstSync: false)
        XCTAssertEqual(result.queries.map(\.name), ["Old"])
        XCTAssertNil(result.queries.first?.folder)
        XCTAssertEqual(result.version, SyncDocument.currentVersion)
    }

    func testFirstSyncIgnoresLineBreaksWhenMatching() throws {
        let oneLine = SavedQuery(id: UUID(), name: "Starter", query: "SELECT Id FROM Lead")
        let threeLines = SavedQuery(id: UUID(), name: "Starter", query: "SELECT Id\nFROM Lead")
        _ = try QuerySync.exchange(SyncDocument(queries: [oneLine]), in: folder, isFirstSync: true)
        let joined = try QuerySync.exchange(SyncDocument(queries: [threeLines]), in: folder, isFirstSync: true)
        XCTAssertEqual(joined.queries, [oneLine])
    }

    func testUnreadableFileIsNotOverwritten() throws {
        let file = folder.appendingPathComponent(QuerySync.fileName)
        let damaged = Data("not json".utf8)
        try damaged.write(to: file)
        XCTAssertThrowsError(try QuerySync.exchange(SyncDocument(), in: folder, isFirstSync: false)) { error in
            XCTAssertEqual(error as? QuerySyncError, .unreadableFile)
        }
        XCTAssertEqual(try Data(contentsOf: file), damaged)
    }

    func testNewerFileIsNotOverwritten() throws {
        let file = folder.appendingPathComponent(QuerySync.fileName)
        let newer = Data(#"{"version":99}"#.utf8)
        try newer.write(to: file)
        XCTAssertThrowsError(try QuerySync.exchange(SyncDocument(), in: folder, isFirstSync: false)) { error in
            XCTAssertEqual(error as? QuerySyncError, .newerVersion)
        }
        XCTAssertEqual(try Data(contentsOf: file), newer)
    }
}
