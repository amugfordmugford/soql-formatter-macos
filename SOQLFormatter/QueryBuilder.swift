//
//  QueryBuilder.swift
//  SOQLFormatter
//

import Foundation

nonisolated enum QueryBuilderError: LocalizedError, Equatable {
    case noValues
    case missingPlaceholder

    var errorDescription: String? {
        switch self {
        case .noValues:
            return "Paste at least one value to build the query."
        case .missingPlaceholder:
            return "Add {variable} to the template where the values should go, for example: WHERE Id IN ({variable})"
        }
    }
}

nonisolated struct BuiltQuery: Equatable {
    let query: String
    let valueCount: Int
    let duplicateCount: Int
}

/// Turns a pasted list of values into a SOQL query.
nonisolated enum QueryBuilder {
    static let placeholder = "{variable}"
    static let valuesPerLine = 10
    /// Salesforce rejects longer SOQL statements.
    static let maximumLength = 100_000

    /// Replaces every placeholder in the template with the quoted, escaped values.
    /// Exact duplicates are dropped; the first of each is kept in order.
    static func build(template: String, input: String) throws -> BuiltQuery {
        guard template.contains(placeholder) else {
            throw QueryBuilderError.missingPlaceholder
        }
        let values = parseValues(input)
        guard !values.isEmpty else {
            throw QueryBuilderError.noValues
        }
        var seen = Set<String>()
        let unique = values.filter { seen.insert($0).inserted }
        return BuiltQuery(
            query: template.replacingOccurrences(of: placeholder, with: valueList(unique)),
            valueCount: unique.count,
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

    private static func valueList(_ values: [String]) -> String {
        var result = ""
        for (index, value) in values.enumerated() {
            if index > 0 {
                result += index % valuesPerLine == 0 ? ",\n" : ", "
            }
            result += quoted(value)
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
