//
//  SOQLChecker.swift
//  SOQLFormatter
//

import Foundation

/// Finds common SOQL mistakes. It isn't a full parser, so when something could be valid it says nothing.
nonisolated enum SOQLChecker {
    typealias Token = SOQLTemplate.Token

    static func problems(in template: SOQLTemplate) -> [SOQLProblem] {
        let tokens = template.tokens
        guard let first = tokens.first else { return [] }
        // The rest of the query can't be read reliably past an open quote.
        if let open = tokens.first(where: isUnclosedString) {
            return [SOQLProblem(message: "A closing quote (') is missing.", edits: closeQuote(open, in: template.text))]
        }

        var problems: [SOQLProblem] = []
        if !first.isWord("SELECT") {
            var edits: [SOQLEdit] = []
            if Spelling.distance(first.text, "SELECT") <= 1 {
                edits = [.replace(first.range, with: "SELECT")]
            } else if tokens.contains(where: { $0.isWord("FROM") }) {
                edits = [.insert("SELECT ", at: first.range.lowerBound)]
            }
            problems.append(SOQLProblem(message: "Start the query with SELECT.", edits: edits))
        }
        for index in tokens.indices where tokens[index].isWord("SELECT") {
            problems += checkQuery(at: index, in: tokens)
        }
        let parentheses = checkParentheses(tokens)
        if parentheses.contains(where: { $0.message.contains("missing") }) {
            // An open parenthesis swallows what follows, which can set off misleading warnings.
            problems.removeAll { $0.edits.isEmpty }
        }
        problems += parentheses
        for token in tokens where token.kind == .string && token.text.contains(QueryBuilder.placeholder) {
            let isWhole = token.text == "'\(QueryBuilder.placeholder)'"
            problems.append(SOQLProblem(
                message: "Remove the quotes around \(QueryBuilder.placeholder). They're added for you.",
                edits: isWhole ? [.replace(token.range, with: QueryBuilder.placeholder)] : []
            ))
        }
        return merged(problems)
    }

    /// Shows a repeated message once, keeping all of its fixes.
    private static func merged(_ problems: [SOQLProblem]) -> [SOQLProblem] {
        var result: [SOQLProblem] = []
        for problem in problems {
            if let index = result.firstIndex(where: { $0.message == problem.message }) {
                result[index].edits += problem.edits
            } else {
                result.append(problem)
            }
        }
        return result
    }

    // MARK: - Queries

    /// In the order SOQL requires.
    private enum Clause: String, CaseIterable {
        case from = "FROM"
        case using = "USING"
        case filter = "WHERE"
        case with = "WITH"
        case group = "GROUP"
        case having = "HAVING"
        case order = "ORDER"
        case limit = "LIMIT"
        case offset = "OFFSET"
        case forUse = "FOR"

        var title: String {
            self == .group || self == .order ? "\(rawValue) BY" : rawValue
        }

        var position: Int {
            Self.allCases.firstIndex(of: self) ?? 0
        }
    }

    private struct Part {
        let clause: Clause
        let keyword: Token
        /// The tokens after the keyword, up to the next clause.
        let content: ArraySlice<Token>
    }

    /// Checks one SELECT, which can be the main query or a subquery.
    private static func checkQuery(at start: Int, in tokens: [Token]) -> [SOQLProblem] {
        let depth = tokens[start].depth
        let end = tokens[(start + 1)...].firstIndex { $0.depth < depth } ?? tokens.count

        var starts: [(clause: Clause, index: Int)] = []
        var contentEnd = end
        for index in (start + 1)..<end where tokens[index].depth == depth && tokens[index].kind == .word {
            if let clause = Clause.allCases.first(where: { tokens[index].isWord($0.rawValue) }) {
                starts.append((clause, index))
            } else if !starts.isEmpty, tokens[index].isWord("ALL") || tokens[index].isWord("UPDATE") {
                // ALL ROWS and UPDATE TRACKING end the query.
                contentEnd = index
                break
            }
        }

        guard starts.contains(where: { $0.clause == .from }) else {
            // Without a FROM, a word like FORM is probably meant to be it.
            let typo = tokens[(start + 1)..<end].first {
                $0.depth == depth && $0.kind == .word && Spelling.distance($0.text, "FROM") <= 1
            }
            return [SOQLProblem(
                message: "Add FROM and an object name after the fields.",
                edits: typo.map { [SOQLEdit.replace($0.range, with: "FROM")] } ?? []
            )]
        }
        let parts = starts.indices.map { position in
            let next = position + 1 < starts.count ? starts[position + 1].index : contentEnd
            return Part(clause: starts[position].clause, keyword: tokens[starts[position].index], content: tokens[(starts[position].index + 1)..<next])
        }

        var problems = checkFields(
            tokens[(start + 1)..<starts[0].index],
            depth: depth,
            isGrouped: parts.contains { $0.clause == .group }
        )
        problems += checkOrder(of: parts)
        for part in parts {
            switch part.clause {
            case .from:
                problems += checkObject(part.content)
            case .filter:
                problems += checkConditions(part.content)
            case .group, .order:
                if part.content.first?.isWord("BY") != true {
                    problems.append(SOQLProblem(
                        message: "Write \(part.clause.title), not just \(part.clause.rawValue).",
                        edits: [.insert(" BY", at: part.keyword.range.upperBound)]
                    ))
                } else if part.content.count == 1 {
                    problems.append(SOQLProblem(message: "Add a field after \(part.clause.title)."))
                }
            case .limit, .offset:
                let isNumber = part.content.first?.text.allSatisfy(\.isNumber) ?? false
                let isVariable = part.content.first?.isSymbol(":") ?? false
                if !isNumber && !isVariable {
                    problems.append(SOQLProblem(message: "Add a number after \(part.clause.title)."))
                }
            case .using, .with, .having, .forUse:
                break
            }
        }
        return problems
    }

    private static func checkOrder(of parts: [Part]) -> [SOQLProblem] {
        var problems: [SOQLProblem] = []
        for clause in Clause.allCases {
            let repeated = parts.indices.filter { parts[$0].clause == clause }
            guard repeated.count > 1 else { continue }
            if clause == .filter {
                // Only a WHERE straight after another one can simply become AND.
                let edits = repeated.dropFirst()
                    .filter { parts[$0 - 1].clause == .filter }
                    .map { SOQLEdit.replace(parts[$0].keyword.range, with: "AND") }
                problems.append(SOQLProblem(
                    message: "WHERE is used twice. Join the conditions with AND or OR.",
                    edits: edits
                ))
            } else {
                problems.append(SOQLProblem(message: "\(clause.title) is used twice."))
            }
        }
        for (first, second) in zip(parts, parts.dropFirst()) where second.clause.position < first.clause.position {
            problems.append(SOQLProblem(message: "Move \(second.clause.title) before \(first.clause.title)."))
        }
        return problems
    }

    // MARK: - SELECT

    private static func checkFields(_ content: ArraySlice<Token>, depth: Int, isGrouped: Bool) -> [SOQLProblem] {
        if content.isEmpty {
            return [SOQLProblem(message: "Add at least one field after SELECT.")]
        }
        // TYPEOF has its own field lists and keywords.
        if content.contains(where: { $0.isWord("TYPEOF") }) {
            return []
        }

        var problems: [SOQLProblem] = []
        let items = content.split(omittingEmptySubsequences: false) { $0.depth == depth && $0.isSymbol(",") }
        if items.contains(where: \.isEmpty) {
            problems.append(SOQLProblem(
                message: "Remove the extra comma in SELECT.",
                edits: extraCommas(in: content, depth: depth).map { SOQLEdit.delete($0.range) }
            ))
        }
        for item in items {
            problems += checkCommas(in: Array(item), depth: depth, isGrouped: isGrouped)
        }
        return problems
    }

    /// Commas with no field before them or, for the last one, after it.
    private static func extraCommas(in content: ArraySlice<Token>, depth: Int) -> [Token] {
        var extra: [Token] = []
        var lastComma: Token?
        var hasField = false
        for token in content {
            if token.depth == depth && token.isSymbol(",") {
                if hasField {
                    lastComma = token
                    hasField = false
                } else {
                    extra.append(token)
                }
            } else {
                hasField = true
            }
        }
        if !hasField, let lastComma {
            extra.append(lastComma)
        }
        return extra
    }

    private static func checkCommas(in item: [Token], depth: Int, isGrouped: Bool) -> [SOQLProblem] {
        var problems: [SOQLProblem] = []
        let isSubquery = item.count > 1 && item[0].isSymbol("(") && item[1].isWord("SELECT")
        let level = item.filter { $0.depth == depth }

        for (position, pair) in zip(level, level.dropFirst()).enumerated() {
            let (first, second) = pair
            guard second.kind == .word else { continue }
            if first.kind == .word {
                // `Name n` is only valid as an alias in a grouped query.
                let isAlias = isGrouped && position == 0 && level.count == 2
                if !isAlias {
                    problems.append(addComma(after: first, message: "Add a comma between \(first.text) and \(second.text)."))
                }
            } else if first.isSymbol(")"), isSubquery {
                problems.append(addComma(after: first, message: "Add a comma before \(second.text)."))
            }
        }
        for index in item.indices.dropFirst(2)
        where item[index].isWord("SELECT") && item[index - 1].isSymbol("(") && item[index - 2].kind == .word
            && item[index - 2].depth == depth {
            problems.append(addComma(after: item[index - 2], message: "Add a comma after \(item[index - 2].text)."))
        }
        return problems
    }

    private static func addComma(after token: Token, message: String) -> SOQLProblem {
        SOQLProblem(message: message, edits: [.insert(",", at: token.range.upperBound)])
    }

    // MARK: - FROM

    private static func checkObject(_ content: ArraySlice<Token>) -> [SOQLProblem] {
        let tokens = Array(content)
        guard let object = tokens.first, object.kind == .word else {
            return [SOQLProblem(message: "Add an object name after FROM.")]
        }
        // An object can have an alias, and older queries list several objects.
        let hasAlias = tokens.count == 2 && tokens[1].kind == .word
        let hasLongAlias = tokens.count == 3 && tokens[1].isWord("AS")
        if tokens.count == 1 || hasAlias || hasLongAlias || tokens.contains(where: { $0.isSymbol(",") }) {
            return []
        }
        var edits: [SOQLEdit] = []
        if tokens[1].kind == .word {
            if Spelling.distance(tokens[1].text, "WHERE") <= 1 {
                edits = [.replace(tokens[1].range, with: "WHERE")]
            } else if tokens.count > 2, isKeyword(tokens[2]) || ["=", "<", ">", "!"].contains(where: { tokens[2].isSymbol($0) }) {
                edits = [.insert("WHERE ", at: tokens[1].range.lowerBound)]
            }
        }
        return [SOQLProblem(
            message: "Check \"\(tokens[1].text)\" after FROM \(object.text). WHERE may be missing or misspelled.",
            edits: edits
        )]
    }

    // MARK: - WHERE

    private static func checkConditions(_ content: ArraySlice<Token>) -> [SOQLProblem] {
        if content.isEmpty {
            return [SOQLProblem(message: "Add a condition after WHERE.")]
        }
        var problems: [SOQLProblem] = []
        var previous: Token?
        var index = content.startIndex
        while index < content.endIndex {
            let token = content[index]
            if Clause.allCases.contains(where: { token.isWord($0.rawValue) }) {
                // Only reached when an open parenthesis runs into the next clause.
                break
            }
            if token.isWord("SELECT") {
                // Subqueries are checked separately.
                index = content[index...].firstIndex { $0.depth < token.depth } ?? content.endIndex
                previous = nil
                continue
            }
            if let previous, let problem = checkCondition(previous, then: token) {
                problems.append(problem)
            }
            previous = token
            index += 1
        }
        if let previous, let problem = checkCondition(previous, then: nil) {
            problems.append(problem)
        }
        return problems
    }

    private static func checkCondition(_ token: Token, then next: Token?) -> SOQLProblem? {
        let endsCondition = next == nil || next?.isSymbol(")") == true || next.map(isJoiner) == true
        let word = token.text.uppercased()

        if isJoiner(token) {
            return endsCondition ? SOQLProblem(message: "Add a condition after \(word).") : nil
        }
        if ["IN", "INCLUDES", "EXCLUDES"].contains(where: { token.isWord($0) }) {
            if next?.isSymbol("(") == true || next?.isSymbol(":") == true { return nil }
            var edits: [SOQLEdit] = []
            if let next, isValue(next) {
                edits = [.insert("(", at: next.range.lowerBound), .insert(")", at: next.range.upperBound)]
            }
            return SOQLProblem(message: "Put the values after \(word) in parentheses.", edits: edits)
        }
        if ["=", "<", ">"].contains(where: { token.isSymbol($0) }) || token.isWord("LIKE") {
            return endsCondition ? SOQLProblem(message: "Add a value after \(word).") : nil
        }
        guard let next else { return nil }

        if isValue(token) && isValue(next) {
            return addComma(after: token, message: "Add a comma between the values.")
        }
        if isValue(token) || token.isSymbol(")") {
            // A function can be followed by an operator, as in CALENDAR_YEAR(CreatedDate) IN (2026).
            let isOperator = token.isSymbol(")") && isKeyword(next)
            guard next.kind == .word, !isJoiner(next), !isOperator else { return nil }
            return SOQLProblem(
                message: "Add AND or OR before \(next.text).",
                edits: [.insert(" AND", at: token.range.upperBound)]
            )
        }
        if token.kind == .word && !isKeyword(token) {
            if next.kind == .placeholder {
                // Several values can be pasted, so IN is safer than =.
                return SOQLProblem(
                    message: "Add an operator, such as IN, after \(token.text).",
                    edits: [.insert("IN (", at: next.range.lowerBound), .insert(")", at: next.range.upperBound)]
                )
            }
            if next.kind == .string {
                return SOQLProblem(
                    message: "Add an operator, such as =, after \(token.text).",
                    edits: [.insert("= ", at: next.range.lowerBound)]
                )
            }
            if next.kind == .word && !isKeyword(next) {
                return SOQLProblem(
                    message: "Something is missing between \(token.text) and \(next.text), such as AND, OR or =."
                )
            }
        }
        return nil
    }

    private static func isJoiner(_ token: Token) -> Bool {
        token.isWord("AND") || token.isWord("OR")
    }

    private static func isKeyword(_ token: Token) -> Bool {
        ["AND", "OR", "NOT", "IN", "LIKE", "INCLUDES", "EXCLUDES"].contains { token.isWord($0) }
    }

    private static func isValue(_ token: Token) -> Bool {
        token.kind == .string || token.kind == .placeholder
    }

    // MARK: - Punctuation

    private static func checkParentheses(_ tokens: [Token]) -> [SOQLProblem] {
        var open: [Int] = []
        var problems: [SOQLProblem] = []
        for index in tokens.indices {
            if tokens[index].isSymbol("(") {
                open.append(index)
            } else if tokens[index].isSymbol(")"), open.popLast() == nil {
                problems.append(SOQLProblem(
                    message: "Remove the extra closing parenthesis.",
                    edits: [.delete(tokens[index].range)]
                ))
            }
        }
        if !open.isEmpty {
            problems.append(SOQLProblem(
                message: open.count == 1
                    ? "A closing parenthesis is missing."
                    : "\(open.count) closing parentheses are missing.",
                edits: open.compactMap { closeParenthesis(at: $0, in: tokens) }
            ))
        }
        return problems
    }

    /// Guesses where an open parenthesis should end, going by what it holds.
    private static func closeParenthesis(at open: Int, in tokens: [Token]) -> SOQLEdit? {
        let inside = tokens[open].depth + 1
        let isList = open > 0 && ["IN", "INCLUDES", "EXCLUDES"].contains { tokens[open - 1].isWord($0) }
        let isFunction = open > 0 && !isList && tokens[open - 1].kind == .word && !isKeyword(tokens[open - 1])
        let isSubquery = open + 1 < tokens.count && tokens[open + 1].isWord("SELECT")

        var last = open
        var hasFrom = false
        for index in tokens.indices.dropFirst(open + 1) {
            let token = tokens[index]
            if token.depth == inside {
                if isSubquery {
                    // A comma or second FROM after the subquery's own FROM belongs to the main query.
                    if hasFrom && (token.isSymbol(",") || token.isWord("FROM")) { break }
                    if token.isWord("FROM") { hasFrom = true }
                } else {
                    if Clause.allCases.contains(where: { token.isWord($0.rawValue) }) { break }
                    if isList && isJoiner(token) { break }
                    if isFunction && token.isSymbol(",") { break }
                }
            }
            last = index
        }
        return last > open ? SOQLEdit.insert(")", at: tokens[last].range.upperBound) : nil
    }

    /// An open quote runs to the end of the text, so guess that it should end before the next
    /// bracket, comma, line break or keyword.
    private static func closeQuote(_ token: Token, in text: String) -> [SOQLEdit] {
        let start = text.index(after: token.range.lowerBound)
        let pattern = #"[),\n]|\s+(AND|OR|WITH|GROUP|ORDER|LIMIT|OFFSET|FOR)\b"#
        var end = text.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: start..<text.endIndex)?
            .lowerBound ?? text.endIndex
        while end > start, text[text.index(before: end)].isWhitespace {
            end = text.index(before: end)
        }
        return end > start ? [.insert("'", at: end)] : []
    }

    private static func isUnclosedString(_ token: Token) -> Bool {
        guard token.kind == .string else { return false }
        guard token.text.count > 1, token.text.last == "'" else { return true }
        // An odd number of backslashes means the last quote is escaped.
        let backslashes = token.text.dropLast().reversed().prefix { $0 == "\\" }.count
        return backslashes % 2 == 1
    }
}
