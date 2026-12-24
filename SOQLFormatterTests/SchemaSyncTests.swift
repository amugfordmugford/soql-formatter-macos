//
//  SchemaSyncTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class SchemaSyncTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func date(_ time: TimeInterval) -> Date {
        Date(timeIntervalSince1970: time)
    }

    private func document(_ org: String, _ object: String, label: String = "", at time: TimeInterval) -> SchemaDocument {
        let object = SchemaObject(name: object, label: label, fields: [], imported: date(time))
        return SchemaDocument(orgs: [SchemaOrg(name: org, objects: [object], imported: date(time))])
    }

    func testCombinesObjectsImportedOnDifferentMacs() {
        let merged = SchemaSync.merge(document("Prod", "Contact", at: 1), document("Prod", "Account", at: 2))
        XCTAssertEqual(merged.orgs.map(\.name), ["Prod"])
        XCTAssertEqual(merged.orgs.first?.objects.map(\.name), ["Account", "Contact"])
        XCTAssertEqual(merged.orgs.first?.imported, date(2))
    }

    func testNewestImportWins() {
        let old = document("Prod", "Contact", label: "Old", at: 1)
        let new = document("Prod", "Contact", label: "New", at: 2)
        XCTAssertEqual(SchemaSync.merge(old, new).orgs.first?.objects.map(\.label), ["New"])
        XCTAssertEqual(SchemaSync.merge(new, old).orgs.first?.objects.map(\.label), ["New"])
    }

    func testRemovedOrgStaysRemovedUntilImportedAgain() {
        let removal = SchemaDocument(removals: [OrgRemoval(name: "Prod", date: date(2))])
        XCTAssertEqual(SchemaSync.merge(document("Prod", "Contact", at: 1), removal).orgs, [])
        XCTAssertEqual(SchemaSync.merge(removal, document("Prod", "Contact", at: 3)).orgs.map(\.name), ["Prod"])
    }

    func testMacsEndUpWithTheSameFields() throws {
        let macA = document("Prod", "Contact", at: 1)
        let macB = document("Foundation", "Campaign", at: 2)
        _ = try SchemaSync.exchange(macA, in: folder, unlessUnchangedSince: nil)
        let onB = try XCTUnwrap(SchemaSync.exchange(macB, in: folder, unlessUnchangedSince: nil))
        let onA = try XCTUnwrap(SchemaSync.exchange(macA, in: folder, unlessUnchangedSince: nil))
        XCTAssertEqual(onA.document, onB.document)
        XCTAssertEqual(onA.document.orgs.map(\.name), ["Foundation", "Prod"])
        // Nothing changed on the second visit, so the file wasn't rewritten.
        XCTAssertEqual(onA.fileDate, onB.fileDate)
        XCTAssertNil(try SchemaSync.exchange(macA, in: folder, unlessUnchangedSince: onA.fileDate))
    }
}
