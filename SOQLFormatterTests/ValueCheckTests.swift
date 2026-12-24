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

    // MARK: - Emails

    func testCompleteAddresses() {
        for value in ["a@x.com", "ann.o'neil+news@mail.example.co.uk", "A_B@tyndale.ca", "x@example.museum"] {
            XCTAssertTrue(EmailChecker.isComplete(value), value)
        }
        for value in [
            "Email", "ann.example.com", "ann@gmail", "ann@gmail.", "ann@.com", "ann@x..com", "@x.com", "a@b@x.com",
            "ann @gmail.com", "Ann Lee <ann@gmail.com>", "ann@gmail.c", "ann@10.0.0.1"
        ] {
            XCTAssertFalse(EmailChecker.isComplete(value), value)
        }
    }

    func testSuggestsCommonDomains() {
        func domain(_ address: String) -> String? { EmailChecker.suggestedDomain(for: address) }
        XCTAssertEqual(domain("a@gmial.com"), "gmail.com")
        XCTAssertEqual(domain("a@Gmail.con"), "gmail.com")
        XCTAssertEqual(domain("a@hotmial.ca"), "hotmail.ca")
        XCTAssertEqual(domain("a@yahoo.co"), "yahoo.com")
        XCTAssertEqual(domain("a@mail.example.con"), "mail.example.com")
        for address in ["a@gmail.com", "a@ymail.com", "a@mail.com", "a@yahoo.ca", "a@yahoo.co.uk", "a@hotmail.fr", "a@startup.co", "a@tyndale.ca"] {
            XCTAssertNil(domain(address), address)
        }
    }

    func testEmailProblems() {
        XCTAssertEqual(EmailChecker.problems(in: ["a@x.com", "%@x.com"]), [])
        XCTAssertEqual(EmailChecker.problems(in: ["Email", "a@x.com", "b@gmail", "c@gmial.com"]), [
            ValueProblem(message: "2 values aren't complete email addresses, such as \"Email\".", remaining: ["a@x.com", "c@gmial.com"]),
            ValueProblem(message: "Did you mean gmail.com in \"c@gmial.com\"?")
        ])
    }

    func testChecksOnlySuitTheField() {
        func problems(_ field: String, _ value: String) -> Int {
            let template = SOQLTemplate("SELECT Id FROM Contact WHERE \(field) IN ({variable})")
            return ValueChecker.problems(in: [value], for: template, org: nil).count
        }
        XCTAssertEqual(problems("Email", "ann@gmail"), 1)
        XCTAssertEqual(problems("Work_Email__c", "ann@gmail"), 1)
        XCTAssertEqual(problems("Account.PersonEmail", "ann@gmail"), 1)
        XCTAssertEqual(problems("Id", "ann@gmail.com"), 1)
        for field in ["Name", "Phone", "Fax", "HasOptedOutOfEmail", "EmailBouncedReason", "External_Id__c"] {
            XCTAssertEqual(problems(field, "ann@gmail"), 0, field)
        }
    }

    // MARK: - Phone numbers

    func testIgnoresPhoneFormatting() {
        for value in ["4165551234", "(416) 555-1234", "416.555.1234", "+1 416 555 1234", "1-416-555-1234", " 416-555-1234 "] {
            XCTAssertEqual(PhoneNumber.canonical(value), "4165551234", value)
        }
        XCTAssertEqual(PhoneNumber.canonical("+44 20 7946 0958"), "+442079460958")
        XCTAssertEqual(PhoneNumber.canonical("+45 1234 5678"), "+4512345678")
        for value in ["Phone", "555-12", "416-555-1234 x22", "ann@x.com"] {
            XCTAssertNil(PhoneNumber.canonical(value), value)
        }
    }

    func testAddsOtherPhoneFormats() throws {
        let formats = PhoneNumber.formats(of: "416.555.1234")
        XCTAssertEqual(formats.first, "416.555.1234")
        XCTAssertEqual(formats.count, 7)
        XCTAssertEqual(Set(formats).count, 7)
        XCTAssertTrue(formats.contains("(416) 555-1234"))
        XCTAssertEqual(PhoneNumber.formats(of: "+44 20 7946 0958"), ["+44 20 7946 0958"])
        XCTAssertEqual(PhoneNumber.formats(of: "416-555-1234 x22"), ["416-555-1234 x22"])

        let input = "4165551234\n(416) 555-1234"
        let plain = try QueryBuilder.build(template: "{variable}", input: input, style: .phone)
        XCTAssertEqual(plain.query, "'4165551234'")
        let all = try QueryBuilder.build(template: "{variable}", input: input, style: .phone, matchesPhoneFormats: true)
        XCTAssertEqual(all.values, ["4165551234"])
        XCTAssertEqual(all.duplicateCount, 1)
        XCTAssertTrue(all.query.hasPrefix("'4165551234', '(416) 555-1234'"))
    }

    func testRecognizesPhoneFields() {
        func template(_ filter: String) -> SOQLTemplate { SOQLTemplate("SELECT Id FROM Contact WHERE \(filter)") }
        for field in ["Phone", "MobilePhone", "Work_Phone__c", "Account.Fax"] {
            XCTAssertEqual(template("\(field) IN ({variable})").valueStyle(in: nil), .phone, field)
        }
        XCTAssertEqual(template("HasOptedOutOfFax = {variable}").valueStyle(in: nil), .text)
        // One value can't be written several ways after an equals sign.
        XCTAssertEqual(template("Phone NOT IN ({variable})").filter?.isList, true)
        XCTAssertEqual(template("Phone = {variable}").filter?.isList, false)
    }

    func testFindsMissingPhoneNumbers() {
        XCTAssertEqual(
            missing(["4165551234", "905 555 0000"], "Id,Phone\n003,(416) 555-1234\n004,(905) 555-0001", .phone),
            ["905 555 0000"]
        )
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
