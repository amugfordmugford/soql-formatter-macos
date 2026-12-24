//
//  SOQLTemplateTests.swift
//  SOQLFormatterTests
//

import XCTest
@testable import SOQLFormatter

final class SOQLTemplateTests: XCTestCase {
    private func field(_ name: String, _ type: String = "string", relationship: String? = nil, to target: String? = nil) -> SchemaField {
        SchemaField(name: name, label: name, type: type, filterable: true, relationshipName: relationship, referenceTo: target.map { [$0] })
    }

    private var org: SchemaOrg {
        SchemaOrg(
            name: "Test",
            objects: [
                SchemaObject(name: "Contact", label: "Contact", fields: [
                    field("Id", "id"), field("Name"), field("Birthdate", "date"),
                    field("AccountId", "reference", relationship: "Account", to: "Account")
                ]),
                SchemaObject(name: "Account", label: "Account", fields: [field("Id", "id"), field("AnnualRevenue", "currency")])
            ],
            imported: Date()
        )
    }

    func testFindsObjectAndFields() {
        let template = SOQLTemplate("select Id, Account.Name, COUNT(Id) total, (SELECT Id FROM Cases) from Contact WHERE Id IN ({variable})")
        XCTAssertEqual(template.objectName, "Contact")
        XCTAssertEqual(template.selected.map(\.name), ["Id", "Account.Name", nil, nil])
    }

    func testAddsAndRemovesFields() {
        let template = SOQLTemplate("SELECT Id, Name\nFROM Contact")
        XCTAssertEqual(template.adding("Email"), "SELECT Id, Name, Email\nFROM Contact")
        XCTAssertEqual(template.adding("name"), template.text)
        XCTAssertEqual(template.removing("Id"), "SELECT Name\nFROM Contact")
        XCTAssertEqual(template.removing("Name"), "SELECT Id\nFROM Contact")
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM Contact").removing("Id"), "SELECT Id FROM Contact")
    }

    func testAddsFirstField() {
        XCTAssertEqual(SOQLTemplate("SELECT FROM Contact").adding("Name"), "SELECT Name FROM Contact")
    }

    func testChangesObject() throws {
        let contact = try XCTUnwrap(org.object("Contact"))
        let account = try XCTUnwrap(org.object("Account"))
        XCTAssertEqual(
            SOQLTemplate("SELECT Id, Name, Owner.Name, Birthdate FROM Contact WHERE Id IN ({variable})").from(account),
            "SELECT Id, Owner.Name FROM Account WHERE Id IN ({variable})"
        )
        XCTAssertEqual(SOQLTemplate("SELECT Name FROM Contact").from(account), "SELECT Id FROM Account")
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM ").from(contact), "SELECT Id FROM Contact ")
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM WHERE Id = 'a'").from(contact), "SELECT Id FROM Contact WHERE Id = 'a'")
        XCTAssertEqual(SOQLTemplate("SELECT Id").from(contact), "SELECT Id\nFROM Contact")
        XCTAssertEqual(SOQLTemplate("SELECT Id WHERE Name = 'A'").from(contact), "SELECT Id\nFROM Contact\nWHERE Name = 'A'")
        XCTAssertEqual(SOQLTemplate("").from(contact), "SELECT Id, Name\nFROM Contact\nWHERE Id IN ({variable})")
    }

    func testFindsFilterField() {
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM Contact WHERE Email NOT IN ({variable})").filter?.fieldName, "Email")
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM Contact WHERE Birthdate >= {variable}").filter?.fieldName, "Birthdate")
        XCTAssertNil(SOQLTemplate("SELECT Id FROM Contact").filter)
    }

    func testFilterInSubqueryUsesThatObject() {
        let inside = SOQLTemplate("SELECT Id FROM Contact WHERE AccountId IN (SELECT Id FROM Account WHERE Name IN ({variable}))")
        XCTAssertEqual(inside.filter?.objectName, "Account")
        let after = SOQLTemplate("SELECT Id FROM Contact WHERE (AccountId IN (SELECT Id FROM Account) OR Name IN ({variable}))")
        XCTAssertEqual(after.filter?.objectName, "Contact")
    }

    func testIgnoresKeywordsInsideText() {
        let template = SOQLTemplate(#"SELECT Id FROM Contact WHERE Title = 'It\'s FROM Lead' AND Id IN ({variable})"#)
        XCTAssertEqual(template.filter?.objectName, "Contact")
    }

    func testChangesFilterField() {
        XCTAssertEqual(
            SOQLTemplate("SELECT Id FROM Contact WHERE Id IN ({variable})").filtering(by: "Email"),
            "SELECT Id FROM Contact WHERE Email IN ({variable})"
        )
    }

    func testValueStyleFollowsFieldType() {
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM Contact WHERE birthdate IN ({variable})").valueStyle(in: org), .date)
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM Contact WHERE Account.AnnualRevenue > {variable}").valueStyle(in: org), .number)
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM Lead WHERE Amount IN ({variable})").valueStyle(in: org), .text)
        XCTAssertEqual(SOQLTemplate("SELECT Id FROM Contact WHERE Birthdate IN ({variable})").valueStyle(in: nil), .text)
    }

    func testFindsUnknownFields() {
        let template = SOQLTemplate("SELECT Id, Nmae, Account.Foo, Unknown__c FROM Contact WHERE Brithdate IN ({variable})")
        let problems = template.fieldProblems(in: org)
        XCTAssertEqual(problems.map(\.message), [
            "Nmae isn't a field on Contact. Did you mean Name?",
            "Unknown__c isn't a field on Contact.",
            "Brithdate isn't a field on Contact. Did you mean Birthdate?"
        ])
        XCTAssertEqual(
            SOQLSuggestion(text: template.text, problems: problems)?.fixedText,
            "SELECT Id, Name, Account.Foo, Unknown__c FROM Contact WHERE Birthdate IN ({variable})"
        )
        XCTAssertEqual(SOQLTemplate("SELECT Id, Foo FROM Lead").fieldProblems(in: org), [])
    }

    func testStarterTemplate() {
        XCTAssertEqual(
            SOQLTemplate.starter(object: "Contact", filterField: "Email", nameField: "Name"),
            "SELECT Id, Name, Email\nFROM Contact\nWHERE Email IN ({variable})"
        )
    }

    func testEachQueryUsesItsOwnOrg() {
        let other = SchemaOrg(
            name: "Other",
            objects: [SchemaObject(name: "Gift", label: "Gift", fields: []), SchemaObject(name: "Contact", label: "Contact", fields: [])],
            imported: Date()
        )
        func resolved(_ text: String, org name: String? = nil) -> String? {
            let query = SavedQuery(id: UUID(), name: "", query: text, org: name)
            return SchemaOrg.resolve(for: query, in: [org, other], preferred: "Test")?.name
        }
        XCTAssertEqual(resolved("SELECT Id FROM Contact", org: "Other"), "Other")
        XCTAssertNil(resolved("SELECT Id FROM Contact", org: "Missing"))
        XCTAssertEqual(resolved("SELECT Id FROM Contact"), "Test")
        XCTAssertEqual(resolved("SELECT Id FROM Gift"), "Other")
        XCTAssertEqual(resolved("SELECT Id FROM Unknown"), "Test")
    }

    func testImportsCommandOutput() throws {
        let json = #"{"status":0,"result":{"name":"Contact","label":"Contact","custom":false,"fields":[{"name":"AccountId","label":"Account ID","type":"reference","filterable":true,"relationshipName":"Account","referenceTo":["Account"]},{"name":"Id","label":"Contact ID","type":"id","filterable":true,"relationshipName":null,"referenceTo":[]}]},"warnings":[]}"#
        let object = try SchemaImport.object(from: Data(json.utf8))
        XCTAssertEqual(object.name, "Contact")
        XCTAssertEqual(object.fields.map(\.name), ["AccountId", "Id"])
        XCTAssertEqual(object.fields.first?.relationshipName, "Account")
    }

    func testReportsFailedCommand() {
        let json = #"{"name":"NoDefaultEnvError","message":"No default environment found.","status":1}"#
        XCTAssertThrowsError(try SchemaImport.object(from: Data(json.utf8))) { error in
            XCTAssertEqual(error as? SchemaImportError, .commandFailed("No default environment found."))
        }
    }

    func testUnquotedValues() throws {
        XCTAssertEqual(try QueryBuilder.build(template: "{variable}", input: "1\n2.5", style: .number).query, "1, 2.5")
        XCTAssertEqual(try QueryBuilder.build(template: "{variable}", input: "2026-12-23", style: .date).query, "2026-12-23")
        XCTAssertThrowsError(try QueryBuilder.build(template: "{variable}", input: "1\n2) OR (Id != null", style: .number)) { error in
            XCTAssertEqual(error as? QueryBuilderError, .invalidValue("2) OR (Id != null", .number))
        }
    }
}
