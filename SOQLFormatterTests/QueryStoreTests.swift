//
//  QueryStoreTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class QueryStoreTests: XCTestCase {
    private let suiteName = "QueryStoreTests"

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testSavedQueriesRoundTrip() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let queries = [SavedQuery(id: UUID(), name: "Test", query: "SELECT Id FROM Lead")]
        QueryStore.save(queries, to: defaults)
        XCTAssertEqual(QueryStore.load(from: defaults), queries)
    }

    func testReadsQueriesSavedByEarlierVersions() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let json = #"[{"id":"7BB57BDF-E5E2-41F7-9903-0178FD862402","name":"Old","query":"SELECT Id FROM Lead"}]"#
        defaults.set(Data(json.utf8), forKey: "savedQueries")
        XCTAssertEqual(QueryStore.load(from: defaults).map(\.name), ["Old"])
    }
}
