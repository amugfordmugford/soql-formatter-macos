//
//  PhoneNumber.swift
//  SOQLFormatter
//

import Foundation

/// Compares phone numbers without their formatting. Salesforce compares them as text, so
/// 4165551234 doesn't match (416) 555-1234.
nonisolated enum PhoneNumber {
    /// The digits, without the 1 in front of a Canadian or US number. Nil if the value
    /// isn't only a phone number, for example when it has an extension.
    static func canonical(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed.allSatisfy({ $0.isWhitespace || "0123456789+()-./".contains($0) }) else { return nil }
        let digits = trimmed.filter { "0123456789".contains($0) }
        guard digits.count > 6 else { return nil }
        if let local = northAmerican(digits, hasPlus: trimmed.hasPrefix("+")) {
            return local
        }
        return trimmed.hasPrefix("+") ? "+" + digits : digits
    }

    /// The value as it was pasted, followed by other common ways to write it.
    /// Numbers from outside Canada and the US are left as they are.
    static func formats(of value: String) -> [String] {
        guard let number = canonical(value), northAmerican(number, hasPlus: false) == number else { return [value] }
        let area = number.prefix(3)
        let exchange = number.dropFirst(3).prefix(3)
        let line = number.suffix(4)
        let common = [
            "(\(area)) \(exchange)-\(line)",
            "\(area)-\(exchange)-\(line)",
            "\(area).\(exchange).\(line)",
            "\(area) \(exchange) \(line)",
            number,
            "+1\(number)",
            "1-\(area)-\(exchange)-\(line)"
        ]
        return [value] + common.filter { $0 != value }
    }

    /// Ten digits, or nil if these can't be a Canadian or US number.
    private static func northAmerican(_ digits: String, hasPlus: Bool) -> String? {
        var local = digits
        if digits.count == 11, digits.first == "1" {
            local.removeFirst()
        } else if hasPlus {
            return nil
        }
        // Area codes and exchanges never start with 0 or 1.
        guard local.count == 10, let area = local.first, let exchange = local.dropFirst(3).first,
              area > "1", exchange > "1" else {
            return nil
        }
        return local
    }
}
