//
//  SOQLLayoutTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class SOQLLayoutTests: XCTestCase {
    private func tidy(_ text: String) -> String {
        SOQLTemplate(text).tidied()
    }

    private func insert(_ text: String) -> String {
        SOQLTemplate(text).addingPlaceholder()
    }

    func testPutsClausesOnTheirOwnLines() {
        XCTAssertEqual(
            tidy("SELECT Id,Name , Email  FROM Contact WHERE Email IN ( {variable} ) AND Age__c >= 5 ORDER BY Name LIMIT 10"),
            "SELECT Id, Name, Email\nFROM Contact\nWHERE Email IN ({variable}) AND Age__c >= 5\nORDER BY Name\nLIMIT 10"
        )
    }

    func testTidyKeepsSubqueriesTextAndDates() {
        XCTAssertEqual(
            tidy("SELECT Id, (SELECT Id FROM Contacts) FROM Account WHERE Name = 'A ,  FROM B' AND CreatedDate > 2026-01-01T00:00:00Z"),
            "SELECT Id, (SELECT Id FROM Contacts)\nFROM Account\nWHERE Name = 'A ,  FROM B' AND CreatedDate > 2026-01-01T00:00:00Z"
        )
    }

    func testTidyLeavesTidyAndUnfinishedQueriesAlone() {
        let query = "SELECT Id\nFROM Contact\nWHERE Id IN ({variable})"
        XCTAssertEqual(tidy(query), query)
        let unfinished = "SELECT Id FROM Contact WHERE Name = 'A"
        XCTAssertEqual(tidy(unfinished), unfinished)
    }

    func testInsertsPlaceholderWhereItBelongs() {
        let base = "SELECT Id\nFROM Contact"
        let cases = [
            (base, "\(base)\nWHERE Id IN ({variable})"),
            ("\(base)\nLIMIT 5", "\(base)\nWHERE Id IN ({variable})\nLIMIT 5"),
            ("\(base)\nWHERE", "\(base)\nWHERE Id IN ({variable})"),
            ("\(base)\nWHERE Email", "\(base)\nWHERE Email IN ({variable})"),
            ("\(base)\nWHERE Email IN", "\(base)\nWHERE Email IN ({variable})"),
            ("\(base)\nWHERE Email IN ()", "\(base)\nWHERE Email IN ({variable})"),
            ("\(base)\nWHERE Email IN (", "\(base)\nWHERE Email IN ({variable})"),
            ("\(base)\nWHERE Email IN ORDER BY Name", "\(base)\nWHERE Email IN ({variable}) ORDER BY Name"),
            ("\(base)\nWHERE Email =", "\(base)\nWHERE Email = {variable}"),
            ("\(base)\nWHERE Name = 'A'", "\(base)\nWHERE Name = 'A' AND Id IN ({variable})"),
            ("\(base)\nWHERE Name = 'A' AND", "\(base)\nWHERE Name = 'A' AND Id IN ({variable})"),
            ("\(base)\nWHERE Active__c = true", "\(base)\nWHERE Active__c = true AND Id IN ({variable})"),
            ("\(base)\nWHERE Name = 'A' OR Name = 'B'", "\(base)\nWHERE (Name = 'A' OR Name = 'B') AND Id IN ({variable})"),
            ("\(base)\nWHERE Id IN ({variable)", "\(base)\nWHERE Id IN ({variable})"),
            ("", "\(base)\nWHERE Id IN ({variable})")
        ]
        for (query, expected) in cases {
            XCTAssertEqual(insert(query), expected, query)
        }
    }

    func testDoesNotInsertASecondPlaceholder() {
        let query = "SELECT Id FROM Contact WHERE Id IN ({variable})"
        XCTAssertEqual(insert(query), query)
    }
}
