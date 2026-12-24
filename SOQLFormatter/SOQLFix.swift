//
//  SOQLFix.swift
//  SOQLFormatter
//

import Foundation

/// One change to the template. An empty range inserts, and an empty replacement deletes.
nonisolated struct SOQLEdit: Equatable {
    let range: Range<String.Index>
    let replacement: String

    static func insert(_ text: String, at index: String.Index) -> SOQLEdit {
        SOQLEdit(range: index..<index, replacement: text)
    }

    static func delete(_ range: Range<String.Index>) -> SOQLEdit {
        SOQLEdit(range: range, replacement: "")
    }

    static func replace(_ range: Range<String.Index>, with text: String) -> SOQLEdit {
        SOQLEdit(range: range, replacement: text)
    }
}

nonisolated struct SOQLProblem: Equatable {
    let message: String
    /// Empty when there's no obvious fix.
    var edits: [SOQLEdit] = []
}

/// The template with every available fix applied.
nonisolated struct SOQLSuggestion: Equatable {
    enum Change {
        case same, added, removed
    }

    struct Segment: Equatable {
        let text: String
        let change: Change
    }

    let fixedText: String
    let segments: [Segment]

    init?(text: String, problems: [SOQLProblem]) {
        let edits = problems.flatMap(\.edits).enumerated().sorted { first, second in
            let one = first.element.range
            let two = second.element.range
            if one.lowerBound != two.lowerBound { return one.lowerBound < two.lowerBound }
            if one.upperBound != two.upperBound { return one.upperBound < two.upperBound }
            return first.offset < second.offset
        }.map(\.element)
        guard !edits.isEmpty else { return nil }

        var segments: [Segment] = []
        func add(_ part: String, _ change: Change) {
            if !part.isEmpty {
                segments.append(Segment(text: part, change: change))
            }
        }

        var position = text.startIndex
        for edit in edits where edit.range.lowerBound >= position {
            add(String(text[position..<edit.range.lowerBound]), .same)
            add(String(text[edit.range]), .removed)
            add(edit.replacement, .added)
            position = edit.range.upperBound
        }
        add(String(text[position...]), .same)

        self.segments = segments
        fixedText = segments.filter { $0.change != .removed }.map(\.text).joined()
    }
}

nonisolated enum Spelling {
    /// The number of single-character slips between two words, ignoring case.
    /// Swapping two neighbouring letters counts as one.
    static func distance(_ first: some StringProtocol, _ second: some StringProtocol) -> Int {
        let a = Array(first.lowercased())
        let b = Array(second.lowercased())
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }

        var rows = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { rows[i][0] = i }
        for j in 0...b.count { rows[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var best = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    best = min(best, rows[i - 2][j - 2] + 1)
                }
                rows[i][j] = best
            }
        }
        return rows[a.count][b.count]
    }

    /// The closest field name, or nil when nothing is close enough to be a likely typo.
    static func closest(to name: String, in names: [String]) -> String? {
        if let custom = names.first(where: { $0.caseInsensitiveCompare(name + "__c") == .orderedSame }) {
            return custom
        }
        let limit = name.count > 5 ? 2 : 1
        let candidates = names
            .filter { abs($0.count - name.count) <= limit }
            .map { (name: $0, distance: distance($0, name)) }
            .filter { $0.distance <= limit }
        return candidates.min { $0.distance < $1.distance }?.name
    }
}
