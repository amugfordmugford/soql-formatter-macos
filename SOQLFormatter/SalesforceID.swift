//
//  SalesforceID.swift
//  SOQLFormatter
//

import Foundation

/// Reads 15- and 18-character Salesforce record IDs.
nonisolated enum SalesforceID {
    /// The 18-character form with its capital letters corrected, or nil if the value can't be an ID.
    /// Both forms of an ID give the same result, so it can be used to compare them.
    static func canonical(_ value: String) -> String? {
        let characters = Array(value)
        guard characters.count == 15 || characters.count == 18,
              characters.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              // Column names such as ContactRecordId can have the right length.
              characters.contains(where: \.isNumber) else {
            return nil
        }
        var letters = Array(characters.prefix(15))
        var suffix = ""
        for block in 0..<3 {
            // Each character added at the end records which of five letters are capitals.
            var capitals = 0
            if characters.count == 18 {
                guard let index = alphabet.firstIndex(of: Character(characters[15 + block].uppercased())) else { return nil }
                capitals = index
                for offset in 0..<5 {
                    let position = block * 5 + offset
                    let isCapital = capitals & (1 << offset) != 0
                    if isCapital && !letters[position].isLetter { return nil }
                    letters[position] = Character(isCapital ? letters[position].uppercased() : letters[position].lowercased())
                }
            } else {
                for offset in 0..<5 where letters[block * 5 + offset].isUppercase {
                    capitals |= 1 << offset
                }
            }
            suffix.append(alphabet[capitals])
        }
        return String(letters) + suffix
    }

    /// The object an ID belongs to, for common standard objects.
    static func objectName(forPrefix prefix: String) -> String? {
        prefixes.first { $0.value == prefix }?.key
    }

    static func prefix(forObject name: String) -> String? {
        prefixes.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ012345")

    private static let prefixes = [
        "Account": "001", "Contact": "003", "User": "005", "Opportunity": "006", "Lead": "00Q",
        "Task": "00T", "Event": "00U", "CampaignMember": "00v", "Case": "500", "Campaign": "701"
    ]
}

/// The kind of ID a filter field holds.
nonisolated enum IDTarget: Equatable {
    /// IDs of one object. The name is nil if it isn't known.
    case one(String?)
    /// A lookup that can point at several objects, or one that isn't imported.
    case any
}

nonisolated struct ValueProblem: Equatable {
    let message: String
    /// The values without the ones that caused the problem, or nil if there's no clear fix.
    var remaining: [String]?

    static func shortened(_ value: String) -> String {
        value.count > 40 ? value.prefix(40) + "…" : value
    }
}

/// Picks the check that suits the filter field. Values for other fields aren't checked.
nonisolated enum ValueChecker {
    static func problems(in values: [String], for template: SOQLTemplate, org: SchemaOrg?) -> [ValueProblem] {
        switch template.valueStyle(in: org) {
        case .id: IDChecker.problems(in: values, target: template.idTarget(in: org))
        case .email: EmailChecker.problems(in: values)
        case .text, .phone, .number, .date, .dateTime, .boolean: []
        }
    }
}

/// Finds pasted values that are unlikely to match anything in an ID field.
nonisolated enum IDChecker {
    static func problems(in values: [String], target: IDTarget) -> [ValueProblem] {
        var valid: [(value: String, prefix: String)] = []
        var invalid: [String] = []
        for value in values {
            if let id = SalesforceID.canonical(value) {
                valid.append((value, String(id.prefix(3))))
            } else {
                invalid.append(value)
            }
        }

        var problems: [ValueProblem] = []
        if let example = invalid.first {
            let message = invalid.count == 1
                ? "\"\(ValueProblem.shortened(example))\" isn't a Salesforce ID."
                : "\(invalid.count.formatted()) values aren't Salesforce IDs, such as \"\(ValueProblem.shortened(example))\"."
            problems.append(ValueProblem(message: message, remaining: valid.isEmpty ? nil : valid.map(\.value)))
        }

        guard case .one(let objectName) = target else { return problems }
        if let objectName, let expected = SalesforceID.prefix(forObject: objectName) {
            let others = valid.filter { $0.prefix != expected }
            if !others.isEmpty {
                let matching = valid.filter { $0.prefix == expected }.map(\.value)
                let message = "\(count(others.count, "ID")) \(others.count == 1 ? "isn't" : "aren't") for \(objectName): \(summary(of: others.map(\.prefix)))."
                // Values that aren't IDs have their own Remove button, so keep them here.
                let kept = values.filter { value in !others.contains { $0.value == value } }
                problems.append(ValueProblem(message: message, remaining: matching.isEmpty ? nil : kept))
            }
        } else if Set(valid.map(\.prefix)).count > 1 {
            problems.append(ValueProblem(message: "These IDs are for more than one object: \(summary(of: valid.map(\.prefix)))."))
        }
        return problems
    }

    /// For example "12 Account, 3 starting with a0B". The most common comes first.
    private static func summary(of prefixes: [String]) -> String {
        let counts = Dictionary(grouping: prefixes, by: { $0 }).mapValues(\.count)
        let sorted = counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        var parts = sorted.prefix(3).map { prefix, count in
            "\(count.formatted()) \(SalesforceID.objectName(forPrefix: prefix) ?? "starting with \(prefix)")"
        }
        if sorted.count > 3 {
            parts.append("and others")
        }
        return parts.joined(separator: ", ")
    }

    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number.formatted()) \(noun)\(number == 1 ? "" : "s")"
    }
}
