//
//  ValueCheckTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class ValueCheckTests: XCTestCase {
    private let short = "001A0000006Vm9r"
    private let long = "001A0000006Vm9rIAC"
    private let contact = "0035g00000AbCdE"

    func testBothFormsOfAnIDMatch() {
        XCTAssertEqual(SalesforceID.canonical(short), long)
        XCTAssertEqual(SalesforceID.canonical(long), long)
        XCTAssertEqual(SalesforceID.canonical(long.lowercased()), long)
    }

    func testRejectsOtherText() {
        for value in ["", "Contact ID", "ContactRecordId", "001A0000006Vm9", "001A0000006Vm9!", "001A0000006Vm9r999"] {
            XCTAssertNil(SalesforceID.canonical(value), value)
        }
    }

    func testSameRecordIsOnlyIncludedOnce() throws {
        let built = try QueryBuilder.build(template: "{variable}", input: "\(short)\n\(long)", style: .id)
        XCTAssertEqual(built.query, "'\(short)'")
        XCTAssertEqual(built.duplicateCount, 1)
        XCTAssertEqual(try QueryBuilder.build(template: "{variable}", input: "\(short)\n\(long)").valueCount, 2)
    }

    func testFindsHeadersAndOtherObjects() {
        XCTAssertEqual(IDChecker.problems(in: [short, long], target: .one("Account")), [])
        XCTAssertEqual(
            IDChecker.problems(in: ["Account ID", short], target: .one("Account")),
            [ValueProblem(message: "\"Account ID\" isn't a Salesforce ID.", remaining: [short])]
        )
        XCTAssertEqual(
            IDChecker.problems(in: ["Header", short, contact], target: .one("Account")).last,
            ValueProblem(message: "1 ID isn't for Account: 1 Contact.", remaining: ["Header", short])
        )
        XCTAssertEqual(
            IDChecker.problems(in: [contact], target: .one("Account")),
            [ValueProblem(message: "1 ID isn't for Account: 1 Contact.", remaining: nil)]
        )
    }

    func testMixedObjects() {
        let custom = "a0B5g00000AbCdE"
        XCTAssertEqual(
            IDChecker.problems(in: [short, contact, contact, custom], target: .one("Custom__c")).map(\.message),
            ["These IDs are for more than one object: 2 Contact, 1 Account, 1 starting with a0B."]
        )
        XCTAssertEqual(IDChecker.problems(in: [short, contact], target: .any), [])
    }

    func testRecognizesIDFields() {
        func target(_ field: String) -> IDTarget? {
            let template = SOQLTemplate("SELECT Id FROM Contact WHERE \(field) IN ({variable})")
            return template.valueStyle(in: nil) == .id ? template.idTarget(in: nil) : nil
        }
        XCTAssertEqual(target("Id"), .one("Contact"))
        XCTAssertEqual(target("AccountId"), .one("Account"))
        XCTAssertEqual(target("Account.Id"), .one("Account"))
        XCTAssertEqual(target("OwnerId"), .any)
        XCTAssertNil(target("Email"))
        XCTAssertNil(target("External_Id__c"))
    }

    // MARK: - Missing values

    private func missing(_ values: [String], _ results: String, _ style: ValueStyle = .text) -> [String] {
        ResultComparison.missing(values, from: results, style: style)
    }

    func testReadsCommonResultFormats() {
        let values = ["a@x.com", "B@x.com", "c@x.com"]
        XCTAssertEqual(missing(values, "Id,Email\n003,A@x.com\n004,\"b@x.com\""), ["c@x.com"])
        XCTAssertEqual(missing(values, "003\ta@x.com\tAnn\n004\tb@x.com\tBob"), ["c@x.com"])
        XCTAssertEqual(missing(values, "│ 003 │ a@x.com │\n│ 004 │ b@x.com │"), ["c@x.com"])
        XCTAssertEqual(missing(values, "  \"Email\": \"a@x.com\",\n  \"Email\": \"b@x.com\""), ["c@x.com"])
        XCTAssertEqual(missing(values, "{\"Id\":\"1\",\"Email\":\"a@x.com\"},{\"Email\":\"b@x.com\"}"), ["c@x.com"])
    }

    func testOnlyWholeCellsCount() {
        XCTAssertEqual(missing(["Ann", "Smith, John"], "1\tAnn Lee\n2\tSmith, John"), ["Ann"])
        XCTAssertEqual(missing(["Smith, John"], "2,\"Smith, John\",x"), [])
    }

    func testMatchesValuesWrittenDifferently() {
        XCTAssertEqual(missing([short], "Id\n\(long)", .id), [])
        XCTAssertEqual(missing(["1250", "7"], "1250.0\n70", .number), ["7"])
        XCTAssertEqual(
            missing(["2026-12-23T09:30:00Z", "2026-12-23T04:30:00-05:00"], "2026-12-23T09:30:00.000+0000", .dateTime),
            []
        )
    }
}
