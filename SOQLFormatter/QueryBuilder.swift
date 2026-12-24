//
//  QueryBuilder.swift
//  SOQLFormatter
//

import Foundation

nonisolated enum QueryBuilderError: LocalizedError, Equatable {
    case emptyTemplate
    case noValues
    case missingPlaceholder
    case invalidValue(String, ValueStyle)

    var errorDescription: String? {
        switch self {
        case .emptyTemplate:
            return "Write a query in the template."
        case .noValues:
            return "Paste at least one value to build the query."
        case .missingPlaceholder:
            return "Add {variable} to the template where the values should go, for example: WHERE Id IN ({variable}). Or clear the values to copy the query as it is."
        case .invalidValue(let value, let style):
            return "The filter field needs \(style.expected), but the list includes \"\(value)\"."
        }
    }
}

/// How values are written in the query. SOQL only allows quotes around text.
nonisolated enum ValueStyle: Equatable {
    case text, id, email, phone, number, date, dateTime, boolean

    var isQuoted: Bool {
        switch self {
        case .text, .id, .email, .phone: true
        case .number, .date, .dateTime, .boolean: false
        }
    }

    var expected: String {
        switch self {
        case .text: "text"
        case .id: "Salesforce IDs"
        case .email: "email addresses"
        case .phone: "phone numbers"
        case .number: "numbers like 1250.50"
        case .date: "dates like 2026-12-23"
        case .dateTime: "times like 2026-12-23T09:30:00Z"
        case .boolean: "true or false"
        }
    }

    fileprivate func accepts(_ value: String) -> Bool {
        let pattern: String
        switch self {
        // Unusual IDs and emails only get a warning, in case the check is wrong.
        case .text, .id, .email, .phone: return true
        case .number: pattern = #"[+-]?[0-9]+(\.[0-9]+)?"#
        case .date: pattern = #"[0-9]{4}-[0-9]{2}-[0-9]{2}"#
        case .dateTime: pattern = #"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})"#
        case .boolean: pattern = "(?i)true|false"
        }
        return value.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
    }
}

nonisolated struct BuiltQuery: Equatable {
    let query: String
    /// The values without duplicates, as they were pasted. Empty for a query that doesn't use any.
    let values: [String]
    let duplicateCount: Int

    var valueCount: Int { values.count }
}

/// Turns a pasted list of values into a SOQL query.
nonisolated enum QueryBuilder {
    static let placeholder = "{variable}"
    static let valuesPerLine = 10
    /// Salesforce rejects longer SOQL statements.
    static let maximumLength = 100_000

    /// Replaces every placeholder in the template with the quoted, escaped values.
    /// Exact duplicates are dropped; the first of each is kept in order. The 15- and 18-character
    /// forms of an ID count as duplicates, and so does one phone number written in different ways.
    ///
    /// A template without a placeholder is used as it is, unless there are values with nowhere to go.
    /// With `matchesPhoneFormats`, each phone number is included in several common formats.
    static func build(
        template: String,
        input: String,
        style: ValueStyle = .text,
        matchesPhoneFormats: Bool = false
    ) throws -> BuiltQuery {
        let values = parseValues(input)
        guard template.contains(placeholder) else {
            let query = template.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { throw QueryBuilderError.emptyTemplate }
            guard values.isEmpty else { throw QueryBuilderError.missingPlaceholder }
            return BuiltQuery(query: query, values: [], duplicateCount: 0)
        }
        guard !values.isEmpty else {
            throw QueryBuilderError.noValues
        }
        var seen = Set<String>()
        let unique = values.filter { value in
            let key: String?
            switch style {
            case .id: key = SalesforceID.canonical(value)
            case .phone: key = PhoneNumber.canonical(value)
            default: key = nil
            }
            return seen.insert(key ?? value).inserted
        }
        // Unquoted values go into the query as they are, so each one must match its type.
        if let invalid = unique.first(where: { !style.accepts($0) }) {
            throw QueryBuilderError.invalidValue(invalid, style)
        }
        let written = style == .phone && matchesPhoneFormats ? unique.flatMap(PhoneNumber.formats) : unique
        return BuiltQuery(
            query: template.replacingOccurrences(of: placeholder, with: valueList(written, style: style)),
            values: unique,
            duplicateCount: values.count - unique.count
        )
    }

    /// Splits on new lines, commas, semicolons and tabs. Spaces inside a value are kept.
    /// A value wrapped in quotes loses its quotes and can contain separators.
    static func parseValues(_ input: String) -> [String] {
        var values: [String] = []
        for line in input.split(whereSeparator: { $0.isNewline }) {
            let characters = Array(line)
            var index = 0
            while index < characters.count {
                if isSeparator(characters[index]) || characters[index].isWhitespace {
                    index += 1
                    continue
                }
                let start = index
                if let close = closingQuote(in: characters, from: start) {
                    let content = String(characters[(start + 1)..<close])
                    append(unescape(content, quote: characters[start]), to: &values)
                    index = close + 1
                } else {
                    while index < characters.count && !isSeparator(characters[index]) {
                        index += 1
                    }
                    append(String(characters[start..<index]), to: &values)
                }
            }
        }
        return values
    }

    /// Wraps a value in single quotes and escapes backslashes and apostrophes.
    static func quoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return "'" + escaped + "'"
    }

    // MARK: - Helpers

    private static func valueList(_ values: [String], style: ValueStyle) -> String {
        var result = ""
        for (index, value) in values.enumerated() {
            if index > 0 {
                result += index % valuesPerLine == 0 ? ",\n" : ", "
            }
            result += style.isQuoted ? quoted(value) : value
        }
        return result
    }

    private static func isSeparator(_ character: Character) -> Bool {
        character == "," || character == ";" || character == "\t"
    }

    private static func append(_ value: String, to values: inout [String]) {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            values.append(trimmed)
        }
    }

    /// Finds the quote that ends a wrapped value: the first matching quote followed by
    /// a separator or the end of the line. This keeps the apostrophe in 'O'Brien'.
    private static func closingQuote(in characters: [Character], from start: Int) -> Int? {
        let quote = characters[start]
        guard quote == "'" || quote == "\"" else { return nil }
        var index = start + 1
        while index < characters.count {
            if characters[index] == quote {
                var next = index + 1
                while next < characters.count && characters[next] == " " {
                    next += 1
                }
                if next == characters.count || isSeparator(characters[next]) {
                    return index
                }
            }
            index += 1
        }
        return nil
    }

    /// Undoes escaping in a value that was already quoted, so it isn't escaped twice.
    private static func unescape(_ value: String, quote: Character) -> String {
        if quote == "\"" {
            return value.replacingOccurrences(of: "\"\"", with: "\"")
        }
        var result = ""
        var isEscaped = false
        for character in value {
            if isEscaped {
                if character != "'" && character != "\\" {
                    result.append("\\")
                }
                result.append(character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else {
                result.append(character)
            }
        }
        if isEscaped {
            result.append("\\")
        }
        return result
    }
}
