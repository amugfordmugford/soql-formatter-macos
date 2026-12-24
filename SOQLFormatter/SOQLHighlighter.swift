//
//  SOQLHighlighter.swift
//  SOQLFormatter
//

import Foundation

/// Decides which parts of a query get which colour.
nonisolated enum SOQLHighlighter {
    enum Kind {
        case keyword, object, field, value, placeholder
    }

    struct Span: Equatable {
        let range: Range<String.Index>
        let kind: Kind
    }

    static func spans(in text: String) -> [Span] {
        let tokens = SOQLTemplate(text).tokens
        return tokens.indices.compactMap { index in
            let previous = index > 0 ? tokens[index - 1] : nil
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            guard let kind = classify(tokens[index], after: previous, before: next) else { return nil }
            return Span(range: tokens[index].range, kind: kind)
        }
    }

    private static func classify(_ token: SOQLTemplate.Token, after previous: SOQLTemplate.Token?, before next: SOQLTemplate.Token?) -> Kind? {
        switch token.kind {
        case .symbol: return nil
        case .string: return .value
        case .placeholder: return .placeholder
        case .word: break
        }
        let word = token.text.uppercased()
        if keywords.contains(word) {
            return .keyword
        }
        if let previous, previous.isWord("FROM") || previous.isWord("WHEN") {
            return .object
        }
        if constants.contains(word) || token.text.first?.isNumber == true {
            return .value
        }
        // Date words such as TODAY come straight after an operator.
        if let previous, ["=", "<", ">"].contains(where: { previous.isSymbol($0) }) {
            return .value
        }
        // Functions such as COUNT( look like keywords.
        return next?.isSymbol("(") == true ? .keyword : .field
    }

    private static let constants: Set<String> = ["NULL", "TRUE", "FALSE"]

    private static let keywords: Set<String> = [
        "SELECT", "FROM", "WHERE", "AND", "OR", "NOT", "IN", "LIKE", "INCLUDES", "EXCLUDES",
        "USING", "SCOPE", "WITH", "SECURITY_ENFORCED", "USER_MODE", "SYSTEM_MODE",
        "GROUP", "ORDER", "BY", "HAVING", "ROLLUP", "CUBE", "ASC", "DESC", "NULLS", "FIRST", "LAST",
        "LIMIT", "OFFSET", "FOR", "VIEW", "REFERENCE", "UPDATE", "TRACKING", "VIEWSTAT", "ALL", "ROWS",
        "TYPEOF", "WHEN", "THEN", "ELSE", "END", "AS"
    ]
}
