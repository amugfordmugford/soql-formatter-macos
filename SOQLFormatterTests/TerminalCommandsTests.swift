//
//  TerminalCommandsTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class TerminalCommandsTests: XCTestCase {
    func testExportListsEachObject() {
        XCTAssertEqual(
            TerminalCommands.export(["Contact", "My_Object__c"], org: "my-org", folder: "~/soql-formatter-macos"),
            "cd ~/soql-formatter-macos && ./scripts/export-fields.sh my-org Contact My_Object__c"
        )
    }

    func testFolderWithSpacesIsQuoted() {
        XCTAssertEqual(
            TerminalCommands.export(["Contact"], org: "my-org", folder: "/Users/me/GitHub Files/app"),
            "cd '/Users/me/GitHub Files/app' && ./scripts/export-fields.sh my-org Contact"
        )
        XCTAssertTrue(TerminalCommands.createZip(folder: "~/My Apps/app").hasPrefix("cd ~/'My Apps/app' && "))
    }

    func testUnusualOrgNamesAreQuoted() {
        XCTAssertEqual(TerminalCommands.quoted("me@example.com"), "me@example.com")
        XCTAssertEqual(TerminalCommands.quoted("My Org"), "'My Org'")
        XCTAssertEqual(TerminalCommands.quoted("Bob's; ls"), "'Bob'\\''s; ls'")
        XCTAssertEqual(TerminalCommands.quoted(""), "''")
    }

    func testCodeCommandsRunInTheProjectFolder() {
        XCTAssertEqual(TerminalCommands.getLatestCode(folder: "~/app"), "cd ~/app && git pull --rebase")
        XCTAssertEqual(
            TerminalCommands.saveChanges(folder: "~/app"),
            "cd ~/app && git add -A && git commit -m \"Describe what you changed\" && git push"
        )
    }

    func testZipIsBuiltOutsideTheProject() {
        let command = TerminalCommands.createZip(folder: "~/app")
        XCTAssertTrue(command.contains("-derivedDataPath ~/Library/Developer/SOQLFormatterBuild "))
        XCTAssertFalse(command.contains(" build/"))
    }

    func testCommandsAreSingleLines() {
        XCTAssertFalse(TerminalCommands.createZip(folder: "~/app").contains("\n"))
    }
}
