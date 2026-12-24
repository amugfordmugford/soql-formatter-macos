//
//  QueryFoldersTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class QueryFoldersTests: XCTestCase {
    private let queries = [
        SavedQuery(id: UUID(), name: "1", query: "", folder: "Leads"),
        SavedQuery(id: UUID(), name: "2", query: ""),
        SavedQuery(id: UUID(), name: "3", query: "", folder: "Donors"),
        SavedQuery(id: UUID(), name: "4", query: "", folder: "Leads")
    ]

    func testNamesAreSortedAndUnique() {
        XCTAssertEqual(QueryFolders.names(in: queries), ["Donors", "Leads"])
    }

    func testSidebarOrder() {
        XCTAssertEqual(QueryFolders.sidebarOrder(queries).map(\.name), ["2", "3", "1", "4"])
    }

    func testResolveTrimsAndReusesExistingFolder() {
        XCTAssertEqual(QueryFolders.resolve("  leads ", in: queries), "Leads")
        XCTAssertEqual(QueryFolders.resolve("Events", in: queries), "Events")
        XCTAssertNil(QueryFolders.resolve("   ", in: queries))
    }
}
