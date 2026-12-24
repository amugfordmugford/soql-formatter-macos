//
//  SOQLCheckerTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class SOQLCheckerTests: XCTestCase {
    private func problems(_ text: String) -> [String] {
        SOQLChecker.problems(in: SOQLTemplate(text)).map(\.message)
    }

    private func fixed(_ text: String) -> String? {
        SOQLSuggestion(text: text, problems: SOQLChecker.problems(in: SOQLTemplate(text)))?.fixedText
    }

    func testMissingCommaAndParenthesis() {
        XCTAssertEqual(
            problems("SELECT Id, Name, Phone Email FROM Contact WHERE Email IN ({variable}"),
            ["Add a comma between Phone and Email.", "A closing parenthesis is missing."]
        )
    }

    func testValidQueriesHaveNoProblems() {
        let valid = [
            "",
            "SELECT Id, Name FROM Contact WHERE Email IN ({variable})",
            "select Id from Contact c where c.Email = {variable} limit 10",
            "SELECT COUNT() FROM Contact",
            "SELECT FIELDS(ALL) FROM Contact LIMIT 200",
            "SELECT toLabel(Status) statusLabel, Id FROM Lead",
            "SELECT LeadSource source, COUNT(Id) total FROM Lead GROUP BY LeadSource HAVING COUNT(Id) > 5 ORDER BY COUNT(Id) DESC NULLS LAST LIMIT 5 OFFSET 2",
            "SELECT Id, (SELECT Id, Name FROM Contacts WHERE Email != null) FROM Account WHERE Id IN ({variable})",
            "SELECT Id FROM Contact WHERE AccountId IN (SELECT Id FROM Account WHERE Name LIKE 'A%') AND Email NOT IN ({variable})",
            "SELECT Id FROM Contact WHERE (NOT Name LIKE 'A%') OR (CreatedDate >= 2026-01-01T00:00:00Z AND Birthdate < LAST_N_DAYS:30)",
            "SELECT Id FROM Contact WHERE CALENDAR_YEAR(CreatedDate) IN (2025, 2026) AND Active__c = true",
            "SELECT Id FROM Contact WHERE Interests__c INCLUDES ('A;B', 'C') WITH SECURITY_ENFORCED ORDER BY Name",
            "SELECT TYPEOF What WHEN Account THEN Phone, Name ELSE Name END FROM Event",
            "SELECT Id FROM Contact USING SCOPE mine WHERE Id IN ({variable}) ALL ROWS",
            #"SELECT Id FROM Contact WHERE LastName = 'O\'Brien' FOR VIEW"#
        ]
        for query in valid {
            XCTAssertEqual(problems(query), [], query)
        }
    }

    func testSelectProblems() {
        XCTAssertEqual(problems("SELECT Id,, Name FROM Contact"), ["Remove the extra comma in SELECT."])
        XCTAssertEqual(problems("SELECT Id, FROM Contact"), ["Remove the extra comma in SELECT."])
        XCTAssertEqual(problems("SELECT FROM Contact"), ["Add at least one field after SELECT."])
        XCTAssertEqual(problems("SELECT Id (SELECT Id FROM Cases) FROM Contact"), ["Add a comma after Id."])
        XCTAssertEqual(problems("SELECT (SELECT Id FROM Cases) Name FROM Contact"), ["Add a comma before Name."])
        XCTAssertEqual(problems("SELECT Id, (SELECT Id Subject FROM Cases) FROM Contact"), ["Add a comma between Id and Subject."])
    }

    func testClauseProblems() {
        XCTAssertEqual(problems("SELECT Id"), ["Add FROM and an object name after the fields."])
        XCTAssertEqual(problems("SELECT Id FROM"), ["Add an object name after FROM."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHRE Id = {variable}"), ["Check \"WHRE\" after FROM Contact. WHERE may be missing or misspelled."])
        XCTAssertEqual(problems("SELECT Id FROM Contact ORDER BY Name WHERE Id = {variable}"), ["Move WHERE before ORDER BY."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Id = 'a' WHERE Id = 'b'"), ["WHERE is used twice. Join the conditions with AND or OR."])
        XCTAssertEqual(problems("SELECT Id FROM Contact ORDER Name"), ["Write ORDER BY, not just ORDER."])
        XCTAssertEqual(problems("SELECT Id FROM Contact LIMIT ten"), ["Add a number after LIMIT."])
    }

    func testWhereProblems() {
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE"), ["Add a condition after WHERE."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Id IN {variable}"), ["Put the values after IN in parentheses."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Id {variable}"), ["Add an operator, such as IN, after Id."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Name = 'A' Email = 'B'"), ["Add AND or OR before Email."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Id IN ({variable}) AND"), ["Add a condition after AND."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Id ="), ["Add a value after =."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Active__c = true Name = 'A'"), ["Something is missing between true and Name, such as AND, OR or =."])
    }

    func testPunctuationProblems() {
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Id IN ({variable}))"), ["Remove the extra closing parenthesis."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Name = 'A"), ["A closing quote (') is missing."])
        XCTAssertEqual(problems("SELECT Id FROM Contact WHERE Id IN ('{variable}')"), ["Remove the quotes around {variable}. They're added for you."])
    }

    func testMissingParenthesisDoesNotCauseOtherWarnings() {
        XCTAssertEqual(
            problems("SELECT COUNT(Id FROM Contact WHERE Name = 'A' ORDER BY Name"),
            ["A closing parenthesis is missing."]
        )
        XCTAssertEqual(
            problems("SELECT Id FROM Contact WHERE Id IN ({variable} ORDER BY Name"),
            ["A closing parenthesis is missing."]
        )
    }

    func testSuggestsFixes() {
        let fixes = [
            ("SELECT Id, Name, Phone Email FROM Contact WHERE Email IN ({variable}",
             "SELECT Id, Name, Phone, Email FROM Contact WHERE Email IN ({variable})"),
            ("SELECT Id FROM Contact WHERE Id IN ({variable} AND Name = 'A' ORDER BY Name",
             "SELECT Id FROM Contact WHERE Id IN ({variable}) AND Name = 'A' ORDER BY Name"),
            ("SELECT Id FROM Contact WHERE (Id = 'a' OR Id = 'b' LIMIT 5",
             "SELECT Id FROM Contact WHERE (Id = 'a' OR Id = 'b') LIMIT 5"),
            ("SELECT Id, (SELECT Id FROM Contacts, Name FROM Account",
             "SELECT Id, (SELECT Id FROM Contacts), Name FROM Account"),
            ("SELECT COUNT(Id FROM Contact", "SELECT COUNT(Id) FROM Contact"),
            ("SELECT Id FROM Contact WHERE Id IN ({variable}))", "SELECT Id FROM Contact WHERE Id IN ({variable})"),
            ("SELECT ,Id,, Name, FROM Contact", "SELECT Id, Name FROM Contact"),
            ("SELECT Id FORM Contact", "SELECT Id FROM Contact"),
            ("SELCT Id FROM Contact", "SELECT Id FROM Contact"),
            ("Id, Name FROM Contact", "SELECT Id, Name FROM Contact"),
            ("SELECT Id FROM Contact WHRE Id = 'a'", "SELECT Id FROM Contact WHERE Id = 'a'"),
            ("SELECT Id FROM Contact Email IN ({variable})", "SELECT Id FROM Contact WHERE Email IN ({variable})"),
            ("SELECT Id FROM Contact WHERE Id = 'a' WHERE Id = 'b'", "SELECT Id FROM Contact WHERE Id = 'a' AND Id = 'b'"),
            ("SELECT Id FROM Contact ORDER Name", "SELECT Id FROM Contact ORDER BY Name"),
            ("SELECT Id FROM Contact WHERE Id IN {variable}", "SELECT Id FROM Contact WHERE Id IN ({variable})"),
            ("SELECT Id FROM Contact WHERE Id {variable}", "SELECT Id FROM Contact WHERE Id IN ({variable})"),
            ("SELECT Id FROM Contact WHERE Id IN ('a' 'b' 'c')", "SELECT Id FROM Contact WHERE Id IN ('a', 'b', 'c')"),
            ("SELECT Id FROM Contact WHERE Name = 'Mary Smith AND Id = 1", "SELECT Id FROM Contact WHERE Name = 'Mary Smith' AND Id = 1"),
            ("SELECT Id FROM Contact WHERE Id IN ('{variable}')", "SELECT Id FROM Contact WHERE Id IN ({variable})")
        ]
        for (query, expected) in fixes {
            XCTAssertEqual(fixed(query), expected, query)
        }
    }

    func testNoSuggestionWhenTheFixIsUnclear() {
        XCTAssertNil(fixed("SELECT Id FROM Contact WHERE"))
        XCTAssertNil(fixed("SELECT Id FROM Contact ORDER BY Name WHERE Id = 'a'"))
        XCTAssertNil(fixed("SELECT Id FROM Contact"))
    }

    func testSuggestionMarksChanges() {
        let text = "SELECT Id,, Name FROM Contact WHERE Id IN ({variable}"
        let suggestion = SOQLSuggestion(text: text, problems: SOQLChecker.problems(in: SOQLTemplate(text)))
        XCTAssertEqual(suggestion?.segments, [
            .init(text: "SELECT Id,", change: .same),
            .init(text: ",", change: .removed),
            .init(text: " Name FROM Contact WHERE Id IN ({variable}", change: .same),
            .init(text: ")", change: .added)
        ])
    }

    func testSpellingDistance() {
        XCTAssertEqual(Spelling.distance("Nmae", "name"), 1)
        XCTAssertEqual(Spelling.distance("WHRE", "WHERE"), 1)
        XCTAssertEqual(Spelling.closest(to: "Active", in: ["Name", "Active__c"]), "Active__c")
        XCTAssertNil(Spelling.closest(to: "Foo", in: ["Name", "Email"]))
    }
}
