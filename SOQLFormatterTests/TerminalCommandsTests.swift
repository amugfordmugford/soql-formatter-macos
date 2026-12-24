//
//  TerminalCommandsTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class TerminalCommandsTests: XCTestCase {
    func testExportListsEachObject() {
        XCTAssertEqual(
            TerminalCommands.export(["Contact", "My_Object__c"], org: "my-org"),
            "cd ~/soql-formatter-macos && ./scripts/export-fields.sh my-org Contact My_Object__c"
        )
    }

    func testUnusualOrgNamesAreQuoted() {
        XCTAssertEqual(TerminalCommands.quoted("me@example.com"), "me@example.com")
        XCTAssertEqual(TerminalCommands.quoted("My Org"), "'My Org'")
        XCTAssertEqual(TerminalCommands.quoted("Bob's; ls"), "'Bob'\\''s; ls'")
        XCTAssertEqual(TerminalCommands.quoted(""), "''")
    }

    func testCommandsAreSingleLines() {
        XCTAssertFalse(TerminalCommands.createZip.contains("\n"))
    }
}
