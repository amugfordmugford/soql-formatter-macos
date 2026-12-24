//
//  EmailChecker.swift
//  SOQLFormatter
//

import Foundation

/// Finds pasted values that aren't complete email addresses, and likely typos in common domains.
/// It can't tell whether an address exists.
nonisolated enum EmailChecker {
    static func problems(in values: [String]) -> [ValueProblem] {
        // A value with % is a pattern for LIKE, not an address.
        let invalid = values.filter { !$0.contains("%") && !isComplete($0) }
        var problems: [ValueProblem] = []
        if let example = invalid.first {
            let message = invalid.count == 1
                ? "\"\(ValueProblem.shortened(example))\" isn't a complete email address."
                : "\(invalid.count.formatted()) values aren't complete email addresses, such as \"\(ValueProblem.shortened(example))\"."
            let removed = Set(invalid)
            let remaining = values.filter { !removed.contains($0) }
            problems.append(ValueProblem(message: message, remaining: remaining.isEmpty ? nil : remaining))
        }

        // There's no button for these, because the address in Salesforce may have the same typo.
        let typos = values.compactMap { value in
            isComplete(value) ? suggestedDomain(for: value).map { (value: value, domain: $0) } : nil
        }
        if let example = typos.first {
            let question = "Did you mean \(example.domain) in \"\(ValueProblem.shortened(example.value))\"?"
            problems.append(ValueProblem(
                message: typos.count == 1 ? question : "\(typos.count.formatted()) addresses may have a typo. \(question)"
            ))
        }
        return problems
    }

    static func isComplete(_ value: String) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty,
              !value.contains(where: { $0.isWhitespace || "<>()[]\\\",;:".contains($0) }) else {
            return false
        }
        let labels = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, !labels.contains(where: \.isEmpty), let ending = labels.last else { return false }
        return ending.count > 1 && !ending.allSatisfy(\.isNumber)
    }

    /// The likely domain when this one looks like a slip, such as gmail.com for gmial.com.
    static func suggestedDomain(for address: String) -> String? {
        guard let at = address.lastIndex(of: "@") else { return nil }
        let domain = address[address.index(after: at)...].lowercased()
        var labels = domain.split(separator: ".").map(String.init)
        guard labels.count > 1 else { return nil }
        let last = labels.count - 1
        if comTypos.contains(labels[last]) {
            labels[last] = "com"
        }
        if labels.count == 2 {
            if let provider = providers.first(where: { $0.value.contains(labels[0]) })?.key {
                labels[0] = provider
            }
            // Gmail has no country versions, and these endings are usually a dropped letter.
            if labels[0] == "gmail" || ["co", "cm", "om"].contains(labels[1]) && providers[labels[0]] != nil {
                labels[1] = "com"
            }
        }
        let suggestion = labels.joined(separator: ".")
        return suggestion == domain ? nil : suggestion
    }

    /// None of these are real endings.
    private static let comTypos: Set<String> = ["con", "cmo", "ocm", "vom", "xom", "comm", "coom", "clm"]

    /// Listed one by one, because a general spelling check would also flag real domains such as ymail.com.
    private static let providers: [String: Set<String>] = [
        "gmail": ["gmial", "gmai", "gamil", "gnail", "gmal", "gmaill", "gmil", "gmsil", "gimail", "gmaol", "gmali"],
        "hotmail": ["hotmial", "hotmal", "hotmai", "homail", "hotnail", "hotmil", "hotamil", "hotmaill", "hotmali"],
        "outlook": ["outlok", "outloook", "oulook", "outllook", "outook", "outlool"],
        "yahoo": ["yaho", "yahooo", "yhoo", "yahho", "yahoi"],
        "icloud": ["iclod", "iclound", "icoud", "iclould"]
    ]
}
