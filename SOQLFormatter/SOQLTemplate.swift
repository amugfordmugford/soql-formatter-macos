//
//  SOQLTemplate.swift
//  SOQLFormatter
//

import Foundation

/// Finds the parts of a template that the field tools need. It isn't a full SOQL parser:
/// anything it doesn't recognize is left alone.
nonisolated struct SOQLTemplate {
    struct SelectedField: Equatable {
        /// Nil for functions and subqueries.
        let name: String?
        let range: Range<String.Index>
    }

    struct Filter: Equatable {
        let fieldName: String
        let range: Range<String.Index>
        /// The object being filtered. In a subquery this isn't the main object.
        let objectName: String?
        /// Whether the values go in a list, as in `IN ({variable})`, where there can be more than one.
        let isList: Bool
    }

    let text: String
    let objectName: String?
    let selected: [SelectedField]
    let filter: Filter?

    let tokens: [Token]

    /// Where the SELECT and FROM keywords end, and where the object name is.
    private let selectEnd: String.Index?
    private let fromEnd: String.Index?
    private let objectRange: Range<String.Index>?

    init(_ text: String) {
        self.text = text
        let tokens = Self.tokenize(text)
        self.tokens = tokens
        let select = tokens.firstIndex { $0.depth == 0 && $0.isWord("SELECT") }
        let from = tokens.firstIndex { $0.depth == 0 && $0.isWord("FROM") }
        selectEnd = select.map { tokens[$0].range.upperBound }
        fromEnd = from.map { tokens[$0].range.upperBound }
        objectName = Self.object(after: from, in: tokens)
        if let from, objectName != nil {
            objectRange = tokens[from + 1].range
        } else {
            objectRange = nil
        }
        if let select, let from, select < from {
            selected = Self.selectedFields(in: tokens[(select + 1)..<from])
        } else {
            selected = []
        }
        filter = Self.findFilter(in: tokens)
    }

    static func starter(object: String, filterField: String, nameField: String?) -> String {
        var fields = ["Id"]
        for field in [nameField, filterField] {
            if let field, !fields.contains(where: { $0.caseInsensitiveCompare(field) == .orderedSame }) {
                fields.append(field)
            }
        }
        return "SELECT \(fields.joined(separator: ", "))\nFROM \(object)\nWHERE \(filterField) IN (\(QueryBuilder.placeholder))"
    }

    func selects(_ field: String) -> Bool {
        index(of: field) != nil
    }

    func adding(_ field: String) -> String {
        guard !selects(field) else { return text }
        var result = text
        guard let last = selected.last else {
            if let selectEnd {
                result.insert(contentsOf: " \(field)", at: selectEnd)
            }
            return result
        }
        result.insert(contentsOf: ", \(field)", at: last.range.upperBound)
        return result
    }

    /// Leaves the text alone if this is the only field, because SELECT can't be empty.
    func removing(_ field: String) -> String {
        guard selected.count > 1, let index = index(of: field) else { return text }
        var result = text
        if index == 0 {
            result.removeSubrange(selected[0].range.lowerBound..<selected[1].range.lowerBound)
        } else {
            result.removeSubrange(selected[index - 1].range.upperBound..<selected[index].range.upperBound)
        }
        return result
    }

    /// Points the query at another object. Selected fields that the new object doesn't have are dropped.
    func from(_ object: SchemaObject) -> String {
        if tokens.isEmpty {
            return Self.starter(object: object.name, filterField: "Id", nameField: object.field("Name")?.name)
        }
        var result = text
        if let objectRange {
            result.replaceSubrange(objectRange, with: object.name)
        } else if let fromEnd {
            result.insert(contentsOf: " \(object.name)", at: fromEnd)
        } else if let filterStart = tokens.first(where: { $0.depth == 0 && $0.isWord("WHERE") })?.range.lowerBound {
            result = text[..<filterStart].trimmingCharacters(in: .whitespacesAndNewlines)
                + "\nFROM \(object.name)\n" + text[filterStart...]
        } else {
            result = result.trimmingCharacters(in: .whitespacesAndNewlines) + "\nFROM \(object.name)"
        }

        for name in SOQLTemplate(result).selected.compactMap(\.name)
        where !name.contains(".") && object.field(name) == nil {
            let current = SOQLTemplate(result)
            if current.selected.count > 1 {
                result = current.removing(name)
            } else if let only = current.selected.first {
                // SELECT can't be left empty.
                result.replaceSubrange(only.range, with: "Id")
            }
        }
        return result
    }

    func filtering(by field: String) -> String {
        guard let filter else { return text }
        var result = text
        result.replaceSubrange(filter.range, with: field)
        return result
    }

    /// How the pasted values should be written, based on the filter field's type.
    func valueStyle(in org: SchemaOrg?) -> ValueStyle {
        guard let filter else { return .text }
        if let org, let object = filter.objectName, let field = org.field(filter.fieldName, on: object) {
            return field.valueStyle
        }
        // Without the field's type, go by names such as Id, AccountId, Work_Email__c and MobilePhone.
        let name = String(filter.fieldName.split(separator: ".").last ?? "")
        if name.hasSuffix("Id") || name.lowercased() == "id" {
            return .id
        }
        let plainName = name.lowercased().replacingOccurrences(of: "__c", with: "")
        if plainName.hasSuffix("email"), plainName != "hasoptedoutofemail" {
            return .email
        }
        return plainName.hasSuffix("phone") || plainName == "fax" ? .phone : .text
    }

    /// Which object's IDs the filter field holds.
    func idTarget(in org: SchemaOrg?) -> IDTarget {
        guard let filter, let object = filter.objectName else { return .any }
        if let field = org?.field(filter.fieldName, on: object), field.type == "reference" {
            let targets = field.referenceTo ?? []
            return targets.count == 1 ? .one(targets[0]) : .any
        }
        if filter.fieldName.caseInsensitiveCompare("Id") == .orderedSame {
            return .one(object)
        }
        // AccountId and Account.Id both hold account IDs. Names like OwnerId don't say which object they're for.
        let name = filter.fieldName.split(separator: ".").suffix(2).joined()
        guard name.hasSuffix("Id") else { return .any }
        let target = String(name.dropLast(2))
        return SalesforceID.prefix(forObject: target) == nil ? .any : .one(target)
    }

    /// Selected fields reached through a lookup, such as Account.Name, described for the field list.
    func relatedFields(on object: SchemaObject, in org: SchemaOrg) -> [SchemaField] {
        var seen = Set<String>()
        return selected.compactMap(\.name)
            .filter { $0.contains(".") && seen.insert($0.lowercased()).inserted }
            .map { path in
                let field = org.field(path, on: object.name)
                return SchemaField(
                    name: path,
                    label: field?.label ?? path,
                    type: field?.type ?? "related",
                    filterable: field?.filterable ?? true
                )
            }
    }

    /// Plain field names that the imported object doesn't have, with the likely name when it looks like a typo.
    func fieldProblems(in org: SchemaOrg?) -> [SOQLProblem] {
        // Fields inside TYPEOF belong to other objects.
        guard let org, !tokens.contains(where: { $0.isWord("TYPEOF") }) else { return [] }

        var used: [(name: String, start: String.Index, object: String)] = []
        if let objectName {
            for field in selected {
                if let name = field.name {
                    used.append((name, field.range.lowerBound, objectName))
                }
            }
        }
        if let filter, let object = filter.objectName {
            used.append((filter.fieldName, filter.range.lowerBound, object))
        }

        var problems: [SOQLProblem] = []
        for (name, start, objectName) in used {
            guard !name.contains("."), let object = org.object(objectName), object.field(name) == nil else { continue }
            var message = "\(name) isn't a field on \(object.name)."
            var edits: [SOQLEdit] = []
            if let match = Spelling.closest(to: name, in: object.fields.map(\.name)) {
                message += " Did you mean \(match)?"
                edits = [.replace(start..<text.index(start, offsetBy: name.count), with: match)]
            }
            if let index = problems.firstIndex(where: { $0.message == message }) {
                problems[index].edits += edits
            } else {
                problems.append(SOQLProblem(message: message, edits: edits))
            }
        }
        return problems
    }

    // MARK: - Tokens

    struct Token {
        enum Kind {
            case word, symbol, string, placeholder
        }

        let kind: Kind
        let text: Substring
        let range: Range<String.Index>
        /// How many parentheses this is inside. A parenthesis has the depth of the text around it.
        let depth: Int

        func isWord(_ word: String) -> Bool {
            kind == .word && text.caseInsensitiveCompare(word) == .orderedSame
        }

        func isSymbol(_ symbol: String) -> Bool {
            kind == .symbol && text == symbol
        }
    }

    private static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var depth = 0
        var index = text.startIndex

        func add(_ kind: Token.Kind, to end: String.Index) {
            tokens.append(Token(kind: kind, text: text[index..<end], range: index..<end, depth: depth))
            index = end
        }

        while index < text.endIndex {
            let character = text[index]
            if character.isWhitespace {
                index = text.index(after: index)
            } else if text[index...].hasPrefix(QueryBuilder.placeholder) {
                add(.placeholder, to: text.index(index, offsetBy: QueryBuilder.placeholder.count))
            } else if character == "'" {
                add(.string, to: endOfString(in: text, from: index))
            } else if isWordCharacter(character) {
                let end = text[index...].firstIndex { !isWordCharacter($0) } ?? text.endIndex
                add(.word, to: end)
            } else {
                if character == ")" {
                    depth = max(0, depth - 1)
                }
                add(.symbol, to: text.index(after: index))
                if character == "(" {
                    depth += 1
                }
            }
        }
        return tokens
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "."
    }

    private static func endOfString(in text: String, from start: String.Index) -> String.Index {
        var index = text.index(after: start)
        var isEscaped = false
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            if isEscaped {
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else if character == "'" {
                return index
            }
        }
        return text.endIndex
    }

    // MARK: - Parts

    private func index(of field: String) -> Int? {
        selected.firstIndex { $0.name?.caseInsensitiveCompare(field) == .orderedSame }
    }

    private static func object(after from: Int?, in tokens: [Token]) -> String? {
        guard let from, from + 1 < tokens.count, tokens[from + 1].kind == .word else { return nil }
        // In `FROM WHERE …` the object hasn't been filled in yet.
        if ["WHERE", "WITH", "GROUP", "ORDER", "LIMIT"].contains(where: { tokens[from + 1].isWord($0) }) { return nil }
        return String(tokens[from + 1].text)
    }

    private static func selectedFields(in tokens: ArraySlice<Token>) -> [SelectedField] {
        tokens
            .split { $0.depth == 0 && $0.isSymbol(",") }
            .compactMap { item in
                guard let first = item.first, let last = item.last else { return nil }
                let isFunction = item.dropFirst().first?.isSymbol("(") ?? false
                return SelectedField(
                    name: first.kind == .word && !isFunction ? String(first.text) : nil,
                    range: first.range.lowerBound..<last.range.upperBound
                )
            }
    }

    /// Looks back from the placeholder for `Field IN (` or `Field =`.
    private static func findFilter(in tokens: [Token]) -> Filter? {
        guard var index = tokens.firstIndex(where: { $0.kind == .placeholder }) else { return nil }
        index -= 1
        guard index >= 0 else { return nil }

        let isList = tokens[index].isSymbol("(")
        if isList {
            index -= 1
            guard index >= 0, tokens[index].isWord("IN") else { return nil }
            index -= 1
            if index >= 0, tokens[index].isWord("NOT") {
                index -= 1
            }
        } else if tokens[index].isWord("LIKE") {
            index -= 1
        } else {
            let start = index
            while index >= 0, ["=", "!", "<", ">"].contains(where: { tokens[index].isSymbol($0) }) {
                index -= 1
            }
            guard index < start else { return nil }
        }

        guard index >= 0, tokens[index].kind == .word else { return nil }
        let field = tokens[index]

        // The nearest FROM that isn't inside a subquery we've already passed.
        var depth = field.depth
        var objectName: String?
        for position in stride(from: index - 1, through: 0, by: -1) {
            depth = min(depth, tokens[position].depth)
            if tokens[position].isWord("FROM"), tokens[position].depth == depth {
                objectName = object(after: position, in: tokens)
                break
            }
        }
        return Filter(fieldName: String(field.text), range: field.range, objectName: objectName, isList: isList)
    }
}
