//
//  SOQLCompletion.swift
//  SOQLFormatter
//

import Foundation

/// Suggests object and field names for the word being typed. It only offers names where one can go,
/// so it stays quiet for keywords and values.
nonisolated struct SOQLCompletion: Equatable {
    struct Item: Equatable, Identifiable {
        /// What goes into the query. Lookups end with a period, so the related field can come next.
        let text: String
        let detail: String

        var id: String { text }
    }

    /// The text to replace.
    let range: Range<String.Index>
    let items: [Item]

    private static let limit = 8

    init?(text: String, cursor: String.Index, org: SchemaOrg?) {
        guard let org else { return nil }
        let tokens = SOQLTemplate(text).tokens
        guard let index = tokens.firstIndex(where: { $0.kind == .word && $0.range.upperBound == cursor }),
              index > 0, tokens[index].text.first?.isNumber == false,
              let scope = Scope(around: index, in: tokens) else {
            return nil
        }

        let word = tokens[index].text
        let start = word.lastIndex(of: ".").map { word.index(after: $0) } ?? word.startIndex
        let typed = String(word[start...])
        let candidates: [Item]

        if tokens[index - 1].isWord("FROM") {
            guard scope.namesObject, !word.contains(".") else { return nil }
            candidates = org.objects.map { Item(text: $0.name, detail: $0.label) }
        } else {
            guard Self.canBeField(index, in: tokens),
                  let objectName = scope.objectName, var object = org.object(objectName) else {
                return nil
            }
            for part in word[..<start].split(separator: ".") {
                guard let next = org.object(lookup: String(part), on: object) else { return nil }
                object = next
            }
            candidates = object.fields.map { Item(text: $0.name, detail: $0.label) }
                + object.fields.compactMap { field in
                    guard let name = field.relationshipName, let target = org.object(lookup: name, on: object) else {
                        return nil
                    }
                    return Item(text: name + ".", detail: "\(target.label) fields")
                }
        }

        let matches = Self.best(candidates, for: typed)
        // Nothing left to suggest once the name is complete.
        if matches.isEmpty || matches.count == 1 && matches[0].text.caseInsensitiveCompare(typed) == .orderedSame {
            return nil
        }
        range = start..<word.endIndex
        items = matches
    }

    // MARK: - Matching

    private static func best(_ items: [Item], for typed: String) -> [Item] {
        var ranked: [(item: Item, rank: Int)] = []
        for item in items {
            if let rank = rank(item, for: typed) {
                ranked.append((item, rank))
            }
        }
        ranked.sort { first, second in
            if first.rank != second.rank {
                return first.rank < second.rank
            }
            return first.item.text.localizedStandardCompare(second.item.text) == .orderedAscending
        }
        return ranked.prefix(limit).map(\.item)
    }

    /// Lower is better. Nil means no match.
    private static func rank(_ item: Item, for typed: String) -> Int? {
        let typed = typed.lowercased()
        let name = item.text.lowercased()
        let label = item.detail.lowercased()
        if typed.isEmpty || name.hasPrefix(typed) { return 0 }
        if label.hasPrefix(typed) { return 1 }
        // One letter is in the middle of nearly every name.
        guard typed.count > 1 else { return nil }
        if name.contains("_" + typed) || label.contains(" " + typed) { return 2 }
        return name.contains(typed) || label.contains(typed) ? 3 : nil
    }

    // MARK: - Position

    /// Whether a field name can start at this token.
    private static func canBeField(_ index: Int, in tokens: [SOQLTemplate.Token]) -> Bool {
        let previous = tokens[index - 1]
        if previous.isWord("NOT") {
            // In `Id NOT IN` an operator comes next. In `WHERE NOT Name = …` it's a field.
            guard index > 1 else { return false }
            let before = tokens[index - 2]
            return before.isSymbol("(") || ["WHERE", "AND", "OR"].contains { before.isWord($0) }
        }
        if ["SELECT", "WHERE", "AND", "OR", "BY", "HAVING"].contains(where: { previous.isWord($0) }) {
            return true
        }
        guard previous.isSymbol(",") || previous.isSymbol("(") else { return false }

        // Names aren't used in a list of values, such as `IN (a, b)`.
        let depth = tokens[index].depth
        guard depth > 0, let open = tokens[..<index].lastIndex(where: { $0.isSymbol("(") && $0.depth == depth - 1 }),
              open > 0 else {
            return true
        }
        return !["IN", "INCLUDES", "EXCLUDES"].contains { tokens[open - 1].isWord($0) }
    }

    /// The SELECT that a token belongs to, which can be a subquery.
    private struct Scope {
        let objectName: String?
        /// False in a subquery like `(SELECT Id FROM Contacts)`, which names a relationship and not an object.
        let namesObject: Bool

        init?(around index: Int, in tokens: [SOQLTemplate.Token]) {
            var depth = tokens[index].depth
            var select: Int?
            for position in stride(from: index - 1, through: 0, by: -1) {
                depth = min(depth, tokens[position].depth)
                if tokens[position].depth == depth, tokens[position].isWord("SELECT") {
                    select = position
                    break
                }
            }
            guard let select else { return nil }

            var name: String?
            for position in tokens.indices[(select + 1)...] {
                if tokens[position].depth < depth { break }
                if tokens[position].depth == depth, tokens[position].isWord("FROM") {
                    if position + 1 < tokens.count, tokens[position + 1].kind == .word {
                        name = String(tokens[position + 1].text)
                    }
                    break
                }
            }
            let isSubquery = depth > 0
            namesObject = !isSubquery || select > 1 && tokens[select - 2].isWord("IN")
            objectName = namesObject ? name : nil
        }
    }
}

nonisolated extension SchemaOrg {
    /// The object a lookup such as Account points at, if it's imported.
    func object(lookup name: String, on object: SchemaObject) -> SchemaObject? {
        let field = object.fields.first { $0.relationshipName?.caseInsensitiveCompare(name) == .orderedSame }
        return field?.referenceTo?.first.flatMap { self.object($0) }
    }
}
