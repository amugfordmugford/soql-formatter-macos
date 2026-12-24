//
//  QueryBuilderTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class QueryBuilderTests: XCTestCase {
    private let template = "SELECT Id FROM Contact WHERE Name IN ({variable})"

    func testKeepsSpacesInsideValues() {
        XCTAssertEqual(QueryBuilder.parseValues("  Mary Smith  \nPat Lee"), ["Mary Smith", "Pat Lee"])
    }

    func testSplitsOnEverySeparator() {
        XCTAssertEqual(QueryBuilder.parseValues("a,b;c\td\ne\r\nf\rg"), ["a", "b", "c", "d", "e", "f", "g"])
    }

    func testIgnoresEmptyEntries() {
        XCTAssertEqual(QueryBuilder.parseValues("a,, ,\n\nb,"), ["a", "b"])
    }

    func testRemovesExistingQuotes() {
        XCTAssertEqual(QueryBuilder.parseValues("'001A', \"001B\"\n'001C'"), ["001A", "001B", "001C"])
    }

    func testQuotedValueCanContainSeparator() {
        XCTAssertEqual(QueryBuilder.parseValues("\"Smith, Mary\",Lee"), ["Smith, Mary", "Lee"])
    }

    func testKeepsApostropheInQuotedValue() {
        XCTAssertEqual(QueryBuilder.parseValues("'O'Brien','Lee'"), ["O'Brien", "Lee"])
    }

    func testUnmatchedQuoteIsKept() {
        XCTAssertEqual(QueryBuilder.parseValues("'Twas\nLee"), ["'Twas", "Lee"])
    }

    func testEscapesApostrophesAndBackslashes() {
        XCTAssertEqual(QueryBuilder.quoted("O'Brien"), #"'O\'Brien'"#)
        XCTAssertEqual(QueryBuilder.quoted(#"a\b"#), #"'a\\b'"#)
    }

    func testDoesNotEscapeTwice() throws {
        let query = try QueryBuilder.build(template: "{variable}", input: #"'O\'Brien'"#)
        XCTAssertEqual(query.query, #"'O\'Brien'"#)
    }

    func testBuildsQuery() throws {
        let query = try QueryBuilder.build(template: template, input: "Mary Smith\nPat Lee")
        XCTAssertEqual(query.query, "SELECT Id FROM Contact WHERE Name IN ('Mary Smith', 'Pat Lee')")
    }

    func testKeepsClausesAfterPlaceholder() throws {
        let query = try QueryBuilder.build(
            template: "SELECT Id FROM Contact WHERE Id IN ({variable}) ORDER BY Name LIMIT 10",
            input: "001A"
        )
        XCTAssertEqual(query.query, "SELECT Id FROM Contact WHERE Id IN ('001A') ORDER BY Name LIMIT 10")
    }

    func testStartsNewLineAfterTenValues() throws {
        let input = (1...11).map(String.init).joined(separator: ",")
        let query = try QueryBuilder.build(template: "{variable}", input: input)
        XCTAssertEqual(query.query, "'1', '2', '3', '4', '5', '6', '7', '8', '9', '10',\n'11'")
    }

    func testRemovesDuplicatesInOrder() throws {
        let built = try QueryBuilder.build(template: "{variable}", input: "b\na\nb\nB")
        XCTAssertEqual(built, BuiltQuery(query: "'b', 'a', 'B'", values: ["b", "a", "B"], duplicateCount: 1))
    }

    func testNoValuesThrows() {
        XCTAssertThrowsError(try QueryBuilder.build(template: template, input: " \n,")) { error in
            XCTAssertEqual(error as? QueryBuilderError, .noValues)
        }
    }

    func testQueryWithoutPlaceholderIsUsedAsItIs() throws {
        let built = try QueryBuilder.build(template: "SELECT Id FROM Contact WHERE CreatedDate = TODAY\n", input: " \n")
        XCTAssertEqual(built, BuiltQuery(query: "SELECT Id FROM Contact WHERE CreatedDate = TODAY", values: [], duplicateCount: 0))
        XCTAssertThrowsError(try QueryBuilder.build(template: " \n", input: "")) { error in
            XCTAssertEqual(error as? QueryBuilderError, .emptyTemplate)
        }
    }

    func testMissingPlaceholderThrows() {
        XCTAssertThrowsError(try QueryBuilder.build(template: "SELECT Id FROM Contact", input: "001A")) { error in
            XCTAssertEqual(error as? QueryBuilderError, .missingPlaceholder)
        }
    }
}
