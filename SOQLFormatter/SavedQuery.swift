//
//  SavedQuery.swift
//  SOQLFormatter
//

import Foundation

nonisolated struct SavedQuery: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var query: String
    /// When the name or template last changed. Missing for queries saved by earlier versions.
    var modified: Date?
    /// The sidebar folder, or nil when the query isn't in one.
    var folder: String?
    /// The Salesforce org this query is for, or nil if none has been chosen.
    var org: String?
}

/// Folders are names stored on the queries, so a folder exists while it has queries in it.
nonisolated enum QueryFolders {
    static func names(in queries: [SavedQuery]) -> [String] {
        Set(queries.compactMap(\.folder)).sorted {
            let order = $0.localizedStandardCompare($1)
            return order == .orderedSame ? $0 < $1 : order == .orderedAscending
        }
    }

    /// The queries as the sidebar shows them: those without a folder first, then each folder.
    static func sidebarOrder(_ queries: [SavedQuery]) -> [SavedQuery] {
        queries.filter { $0.folder == nil } + names(in: queries).flatMap { name in
            queries.filter { $0.folder == name }
        }
    }

    /// Cleans up a typed name and reuses an existing folder that differs only in case.
    static func resolve(_ name: String, in queries: [SavedQuery]) -> String? {
        let trimmed = name
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return names(in: queries).first { $0.caseInsensitiveCompare(trimmed) == .orderedSame } ?? trimmed
    }
}

/// Records a deletion so that sync doesn't bring the query back from another device.
nonisolated struct DeletedQuery: Codable, Equatable, Identifiable {
    /// How long a deleted query can be restored.
    static let daysKept = 30

    let id: UUID
    var date: Date
    /// The query itself while it can still be restored. The record stays after this is gone.
    var query: SavedQuery?

    func isRestorable(at now: Date) -> Bool {
        query != nil && now.timeIntervalSince(date) < Double(Self.daysKept) * 86_400
    }

    /// Forgets the query once it can't be restored any more.
    func pruned(at now: Date) -> DeletedQuery {
        isRestorable(at: now) ? self : DeletedQuery(id: id, date: date)
    }
}

/// Loads and saves the query list in UserDefaults.
nonisolated enum QueryStore {
    private static let key = "savedQueries"
    private static let deletionsKey = "deletedQueries"

    static func load(from defaults: UserDefaults = .standard) -> [SavedQuery] {
        guard let data = defaults.data(forKey: key),
              let queries = try? JSONDecoder().decode([SavedQuery].self, from: data) else {
            return starterQueries
        }
        return queries
    }

    static func save(_ queries: [SavedQuery], to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(queries) {
            defaults.set(data, forKey: key)
        }
    }

    static func loadDeletions(from defaults: UserDefaults = .standard) -> [DeletedQuery] {
        guard let data = defaults.data(forKey: deletionsKey) else { return [] }
        return (try? JSONDecoder().decode([DeletedQuery].self, from: data)) ?? []
    }

    static func saveDeletions(_ deletions: [DeletedQuery], to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(deletions) {
            defaults.set(data, forKey: deletionsKey)
        }
    }

    private static var starterQueries: [SavedQuery] {
        [
            SavedQuery(id: UUID(), name: "Contacts by Email", query: "SELECT Id, Name, Email\nFROM Contact\nWHERE Email IN ({variable})"),
            SavedQuery(id: UUID(), name: "Leads by ID", query: "SELECT Id, Name, Company\nFROM Lead\nWHERE Id IN ({variable})")
        ]
    }
}
