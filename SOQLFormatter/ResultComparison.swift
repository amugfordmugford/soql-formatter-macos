//
//  ResultComparison.swift
//  SOQLFormatter
//

import Foundation

/// Finds which of a query's values are missing from its results.
nonisolated enum ResultComparison {
    /// The values that don't appear as a whole cell in the pasted results, in their original order.
    static func missing(_ values: [String], from results: String, style: ValueStyle) -> [String] {
        let found = Set(cells(in: results).map { key(for: $0, style: style) })
        return values.filter { !found.contains(key(for: $0, style: style)) }
    }

    /// Reads CSV, columns copied from a spreadsheet or web page, tables from the Salesforce CLI, and JSON.
    /// Each line is split in several ways, because a name can contain what another format uses as a separator.
    static func cells(in results: String) -> Set<String> {
        var cells = Set<String>()
        for line in results.split(whereSeparator: \.isNewline) {
            let line = String(line)
            var parts = [line] + QueryBuilder.parseValues(line)
            parts += line.split(separator: "\t").map(String.init)
            if line.contains(where: isTableBorder) {
                parts += line.split(whereSeparator: isTableBorder).map(String.init)
            }
            if line.contains("\":") || line.contains("\" :") {
                parts += quotedStrings(in: line)
            }
            for part in parts {
                let cell = part.trimmingCharacters(in: .whitespaces)
                if !cell.isEmpty {
                    cells.insert(cell)
                }
            }
        }
        return cells
    }

    /// Values with the same key match the same records in Salesforce.
    static func key(for value: String, style: ValueStyle) -> String {
        switch style {
        case .id:
            return SalesforceID.canonical(value) ?? value
        case .phone:
            return PhoneNumber.canonical(value) ?? value.lowercased()
        case .number:
            return Decimal(string: value).map { "\($0)" } ?? value
        case .dateTime:
            return date(from: value).map { "\($0.timeIntervalSince1970)" } ?? value
        case .text, .email, .date, .boolean:
            // Salesforce ignores case when it compares text.
            return value.lowercased()
        }
    }

    private static func isTableBorder(_ character: Character) -> Bool {
        character == "|" || character == "│"
    }

    /// The text between double quotes, for JSON.
    private static func quotedStrings(in line: String) -> [String] {
        var strings: [String] = []
        var current: String?
        var isEscaped = false
        for character in line {
            if isEscaped {
                current?.append(character)
                isEscaped = false
            } else if character == "\\", current != nil {
                isEscaped = true
            } else if character == "\"" {
                if let string = current {
                    strings.append(string)
                    current = nil
                } else {
                    current = ""
                }
            } else {
                current?.append(character)
            }
        }
        return strings
    }

    /// Salesforce returns times like 2026-12-23T09:30:00.000+0000, which can be written other ways in a query.
    private static func date(from value: String) -> Date? {
        let normalized = value
            .replacingOccurrences(of: #"\.[0-9]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"([+-][0-9]{2})([0-9]{2})$"#, with: "$1:$2", options: .regularExpression)
        return ISO8601DateFormatter().date(from: normalized)
    }
}
