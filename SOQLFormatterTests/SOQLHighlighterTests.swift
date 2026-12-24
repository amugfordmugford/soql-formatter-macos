//
//  SOQLHighlighterTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class SOQLHighlighterTests: XCTestCase {
    private func words(_ kind: SOQLHighlighter.Kind, in text: String) -> [String] {
        SOQLHighlighter.spans(in: text).filter { $0.kind == kind }.map { String(text[$0.range]) }
    }

    func testColoursEachPart() {
        let query = "SELECT Id, Name FROM TargetX_SRMb__Application__c WHERE TargetX_SRMb__Contact__c IN ('003A','003B')"
        XCTAssertEqual(words(.keyword, in: query), ["SELECT", "FROM", "WHERE", "IN"])
        XCTAssertEqual(words(.field, in: query), ["Id", "Name", "TargetX_SRMb__Contact__c"])
        XCTAssertEqual(words(.object, in: query), ["TargetX_SRMb__Application__c"])
        XCTAssertEqual(words(.value, in: query), ["'003A'", "'003B'"])
    }

    func testColoursValuesAndFunctions() {
        let query = "SELECT COUNT(Id) FROM Lead WHERE CreatedDate = TODAY AND Active__c = true AND Score__c > 5 AND Id IN ({variable})"
        XCTAssertEqual(words(.value, in: query), ["TODAY", "true", "5"])
        XCTAssertEqual(words(.placeholder, in: query), ["{variable}"])
        XCTAssertEqual(words(.keyword, in: query).prefix(2), ["SELECT", "COUNT"])
    }
}
