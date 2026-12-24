//
//  SOQLCompletionTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class SOQLCompletionTests: XCTestCase {
    private func field(_ name: String, _ label: String, relationship: String? = nil, to target: String? = nil) -> SchemaField {
        SchemaField(
            name: name, label: label, type: target == nil ? "string" : "reference", filterable: true,
            relationshipName: relationship, referenceTo: target.map { [$0] }
        )
    }

    private var org: SchemaOrg {
        SchemaOrg(name: "Test", objects: [
            SchemaObject(name: "Contact", label: "Contact", fields: [
                field("Id", "Contact ID"), field("Email", "Email"), field("Name", "Full Name"),
                field("Start_Term__c", "Entry Term"),
                field("AccountId", "Account ID", relationship: "Account", to: "Account")
            ]),
            SchemaObject(name: "Account", label: "Account", fields: [field("Name", "Account Name"), field("Industry", "Industry")])
        ], imported: Date())
    }

    /// Suggests at the | in the text.
    private func suggestions(_ marked: String) -> [String] {
        let parts = marked.components(separatedBy: "|")
        let text = parts.joined()
        let cursor = text.index(text.startIndex, offsetBy: parts[0].count)
        return SOQLCompletion(text: text, cursor: cursor, org: org)?.items.map(\.text) ?? []
    }

    func testSuggestsFields() {
        XCTAssertEqual(suggestions("SELECT Id, Em| FROM Contact"), ["Email"])
        XCTAssertEqual(suggestions("SELECT Id FROM Contact WHERE em|"), ["Email"])
        XCTAssertEqual(suggestions("SELECT Id FROM Contact WHERE Id = 'a' AND (Em|"), ["Email"])
        XCTAssertEqual(suggestions("SELECT Id FROM Contact ORDER BY Id, Em|"), ["Email"])
        XCTAssertEqual(suggestions("SELECT COUNT(Em|) FROM Contact"), ["Email"])
        XCTAssertEqual(suggestions("SELECT Id FROM Contact WHERE NOT Em|"), ["Email"])
    }

    func testMatchesLabelsAndMiddleWords() {
        XCTAssertEqual(suggestions("SELECT Entry| FROM Contact"), ["Start_Term__c"])
        XCTAssertEqual(suggestions("SELECT te| FROM Contact"), ["Start_Term__c"])
    }

    func testSuggestsObjects() {
        XCTAssertEqual(suggestions("SELECT Id FROM Con|"), ["Contact"])
        XCTAssertEqual(suggestions("SELECT Id FROM Account WHERE Id IN (SELECT AccountId FROM Con|)"), ["Contact"])
        XCTAssertEqual(suggestions("SELECT Id, (SELECT Id FROM Con|) FROM Account"), [])
    }

    func testFollowsLookups() {
        XCTAssertEqual(suggestions("SELECT Acc| FROM Contact"), ["Account.", "AccountId"])
        XCTAssertEqual(suggestions("SELECT Account.| FROM Contact"), ["Industry", "Name"])
        XCTAssertEqual(suggestions("SELECT Account.Ind| FROM Contact"), ["Industry"])
    }

    func testUsesTheSubquerysObject() {
        XCTAssertEqual(suggestions("SELECT Ind| FROM Account WHERE Id IN (SELECT AccountId FROM Contact)"), ["Industry"])
        XCTAssertEqual(suggestions("SELECT Id FROM Account WHERE Id IN (SELECT Em| FROM Contact)"), ["Email"])
        XCTAssertEqual(suggestions("SELECT Id FROM Account WHERE Id IN (SELECT AccountId FROM Contact) AND Ind|"), ["Industry"])
    }

    func testStaysQuietForKeywordsAndValues() {
        for text in [
            "SELECT Email E|", "SEL|", "SELECT Id FROM Contact WHERE Email I|", "SELECT Id FROM Contact WHERE Email NOT I|",
            "SELECT Id FROM Contact WHERE Email = E|", "SELECT Id FROM Contact WHERE Email IN (E|",
            "SELECT Id FROM Contact WHERE Email IN (a, E|", "SELECT Id FROM Contact WHERE Email = 'E|'",
            "SELECT Id FROM Contact WHERE Email IN ({E|", "SELECT Email| FROM Contact", "SELECT Em|ail FROM Contact"
        ] {
            XCTAssertEqual(suggestions(text), [], text)
        }
    }

    func testReplacesOnlyTheLastPart() throws {
        var text = "SELECT Account.ind FROM Contact"
        let cursor = try XCTUnwrap(text.range(of: "ind")).upperBound
        let completion = try XCTUnwrap(SOQLCompletion(text: text, cursor: cursor, org: org))
        text.replaceSubrange(completion.range, with: completion.items[0].text)
        XCTAssertEqual(text, "SELECT Account.Industry FROM Contact")
    }

    func testListsSelectedRelatedFields() throws {
        let contact = try XCTUnwrap(org.object("Contact"))
        let related = SOQLTemplate("SELECT Id, Account.Industry, account.industry, Owner.Name FROM Contact").relatedFields(on: contact, in: org)
        XCTAssertEqual(related.map(\.name), ["Account.Industry", "Owner.Name"])
        XCTAssertEqual(related.map(\.label), ["Industry", "Owner.Name"])
    }
}
