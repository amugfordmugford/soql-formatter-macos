//
//  SOQLLayout.swift
//  SOQLFormatter
//

import Foundation

nonisolated extension SOQLTemplate {
    // MARK: - Tidy Layout

    /// The query with each main clause on its own line and even spacing. Text in quotes isn't touched.
    func tidied() -> String {
        // Past an open quote there's no telling what is text and what is query.
        if tokens.contains(where: SOQLChecker.isUnclosedString) { return text }

        var result = ""
        var previous: Token?
        for token in tokens {
            if let previous {
                let hasGap = previous.range.upperBound < token.range.lowerBound
                if startsLine(token) {
                    result += "\n"
                } else if token.isSymbol(",") || token.isSymbol(")") || previous.isSymbol("(") {
                    // No space before these, or after an opening parenthesis.
                } else if previous.isSymbol(",") || hasGap {
                    result += " "
                }
            }
            result += token.text
            previous = token
        }
        return result
    }

    private func startsLine(_ token: Token) -> Bool {
        token.depth == 0
            && ["FROM", "WHERE", "WITH", "GROUP", "HAVING", "ORDER", "LIMIT", "OFFSET", "FOR"].contains { token.isWord($0) }
    }

    // MARK: - Insert {variable}

    /// Puts the placeholder where the query is waiting for values, or adds a condition for it.
    func addingPlaceholder() -> String {
        if text.contains(QueryBuilder.placeholder) { return text }
        if tokens.isEmpty {
            return Self.starter(object: "Contact", filterField: "Id", nameField: nil)
        }
        if let repaired = repairingPlaceholder() ?? fillingEmptyList() {
            return repaired
        }
        guard let start = tokens.firstIndex(where: { $0.depth == 0 && $0.isWord("WHERE") }) else {
            return addingWhere()
        }

        let end = tokens[(start + 1)...].firstIndex(where: endsConditions) ?? tokens.count
        let conditions = tokens[(start + 1)..<end]
        var result = text
        result.insert(contentsOf: ending(for: conditions), at: tokens[end - 1].range.upperBound)

        // AND binds tighter than OR, so existing OR conditions need brackets to keep their meaning.
        if let first = conditions.first, let last = conditions.last, completes(last, in: conditions),
           conditions.contains(where: { $0.depth == 0 && $0.isWord("OR") }) {
            result = text
            result.insert(contentsOf: ") AND " + Self.newCondition, at: last.range.upperBound)
            result.insert("(", at: first.range.lowerBound)
        }
        return result
    }

    private static let newCondition = "Id IN (\(QueryBuilder.placeholder))"

    /// Fixes a placeholder that has lost one of its braces.
    private func repairingPlaceholder() -> String? {
        guard let index = tokens.firstIndex(where: { $0.isWord("variable") }) else { return nil }
        let hasOpen = index > 0 && tokens[index - 1].isSymbol("{")
        let hasClose = index + 1 < tokens.count && tokens[index + 1].isSymbol("}")
        guard hasOpen || hasClose else { return nil }
        let start = tokens[hasOpen ? index - 1 : index].range.lowerBound
        let end = tokens[hasClose ? index + 1 : index].range.upperBound
        var result = text
        result.replaceSubrange(start..<end, with: QueryBuilder.placeholder)
        return result
    }

    /// Fills `IN ()`, or `IN` with nothing after it.
    private func fillingEmptyList() -> String? {
        for index in tokens.indices where ["IN", "INCLUDES", "EXCLUDES"].contains(where: { tokens[index].isWord($0) }) {
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            let afterNext = index + 2 < tokens.count ? tokens[index + 2] : nil
            var result = text
            if let next, next.isSymbol("(") {
                if afterNext == nil {
                    result.insert(contentsOf: QueryBuilder.placeholder + ")", at: next.range.upperBound)
                    return result
                }
                if let afterNext, afterNext.isSymbol(")") {
                    result.replaceSubrange(next.range.upperBound..<afterNext.range.lowerBound, with: QueryBuilder.placeholder)
                    return result
                }
            } else if next.map({ isJoiner($0) || $0.isSymbol(")") || endsConditions($0) }) ?? true {
                result.insert(contentsOf: " (\(QueryBuilder.placeholder))", at: tokens[index].range.upperBound)
                return result
            }
        }
        return nil
    }

    private func addingWhere() -> String {
        let from = tokens.firstIndex { $0.depth == 0 && $0.isWord("FROM") } ?? 0
        let next = tokens[from...].first(where: endsConditions)?.range.lowerBound ?? text.endIndex
        let before = text[..<next].trimmingCharacters(in: .whitespacesAndNewlines)
        let after = text[next...].trimmingCharacters(in: .whitespacesAndNewlines)
        return before + "\nWHERE " + Self.newCondition + (after.isEmpty ? "" : "\n" + after)
    }

    /// What to add after the existing conditions so that they lead into the placeholder.
    private func ending(for conditions: ArraySlice<Token>) -> String {
        guard let last = conditions.last, !isJoiner(last) else {
            return " " + Self.newCondition
        }
        if isOperator(last) {
            return " " + QueryBuilder.placeholder
        }
        if !completes(last, in: conditions) {
            return " IN (\(QueryBuilder.placeholder))"
        }
        return " AND " + Self.newCondition
    }

    /// False when the conditions stop at a joiner, an operator or a field with nothing after it.
    private func completes(_ last: Token, in conditions: ArraySlice<Token>) -> Bool {
        if isJoiner(last) || isOperator(last) { return false }
        guard last.kind == .word else { return true }
        guard let previous = conditions.dropLast().last else { return false }
        return !isJoiner(previous) && !previous.isWord("NOT") && !previous.isSymbol("(")
    }

    private func isJoiner(_ token: Token) -> Bool {
        token.isWord("AND") || token.isWord("OR")
    }

    private func isOperator(_ token: Token) -> Bool {
        token.isWord("LIKE") || ["=", "<", ">"].contains { token.isSymbol($0) }
    }

    private func endsConditions(_ token: Token) -> Bool {
        token.depth == 0
            && ["WITH", "GROUP", "HAVING", "ORDER", "LIMIT", "OFFSET", "FOR", "ALL", "UPDATE"].contains { token.isWord($0) }
    }
}
