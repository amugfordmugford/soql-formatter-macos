//
//  QueryLibrary.swift
//  SOQLFormatter
//

import Foundation
import Observation

/// Owns the saved queries. Every change is saved on this Mac, then synced if a folder is set.
@Observable
final class QueryLibrary {
    private(set) var queries: [SavedQuery]
    private(set) var syncFolder: URL?
    private(set) var lastSynced: Date?
    private(set) var syncError: String?

    private var deletions: [DeletedQuery]
    @ObservationIgnored private var isFirstSync = false
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var needsAnotherSync = false
    @ObservationIgnored private var scheduledSync: Task<Void, Never>?

    private static let bookmarkKey = "syncFolderBookmark"
    private static let hasSyncedKey = "hasSyncedWithFolder"

    init() {
        queries = QueryStore.load()
        deletions = QueryStore.loadDeletions().map { $0.pruned(at: Date()) }
        isFirstSync = !UserDefaults.standard.bool(forKey: Self.hasSyncedKey)
        restoreSyncFolder()
    }

    // MARK: - Editing

    func add(
        named name: String = "New Query",
        template: String? = nil,
        in folder: String? = nil,
        org: String? = nil
    ) -> SavedQuery.ID {
        let query = SavedQuery(
            id: UUID(),
            name: name,
            query: template ?? SOQLTemplate.starter(object: "Contact", filterField: "Id", nameField: nil),
            modified: Date(),
            folder: folder,
            org: org
        )
        queries.append(query)
        didEdit()
        return query.id
    }

    func duplicate(_ query: SavedQuery) -> SavedQuery.ID {
        let copy = SavedQuery(
            id: UUID(),
            name: "\(query.name) copy",
            query: query.query,
            modified: Date(),
            folder: query.folder,
            org: query.org
        )
        let index = queries.firstIndex { $0.id == query.id } ?? queries.count - 1
        queries.insert(copy, at: index + 1)
        didEdit()
        return copy.id
    }

    func update(_ id: SavedQuery.ID, query: String) {
        guard let index = queries.firstIndex(where: { $0.id == id }), queries[index].query != query else { return }
        queries[index].query = query
        queries[index].modified = Date()
        didEdit()
    }

    func rename(_ id: SavedQuery.ID, to name: String) {
        guard let index = queries.firstIndex(where: { $0.id == id }), queries[index].name != name else { return }
        queries[index].name = name
        queries[index].modified = Date()
        didEdit()
    }

    func setOrg(_ org: String, for id: SavedQuery.ID) {
        guard let index = queries.firstIndex(where: { $0.id == id }), queries[index].org != org else { return }
        queries[index].org = org
        queries[index].modified = Date()
        didEdit()
    }

    func move(_ id: SavedQuery.ID, to folder: String?) {
        setFolder(folder) { $0.id == id }
    }

    func renameFolder(_ name: String, to newName: String) {
        setFolder(newName) { $0.folder == name }
    }

    /// Keeps the queries and moves them out of the folder.
    func removeFolder(_ name: String) {
        setFolder(nil) { $0.folder == name }
    }

    private func setFolder(_ folder: String?, where matches: (SavedQuery) -> Bool) {
        var updated = queries
        for index in updated.indices where matches(updated[index]) && updated[index].folder != folder {
            updated[index].folder = folder
            updated[index].modified = Date()
        }
        if updated != queries {
            queries = updated
            didEdit()
        }
    }

    func delete(_ id: SavedQuery.ID) {
        guard let query = queries.first(where: { $0.id == id }) else { return }
        queries.removeAll { $0.id == id }
        deletions.removeAll { $0.id == id }
        // An edit from another Mac can be dated slightly ahead of this one's clock.
        let date = max(Date(), (query.modified ?? .distantPast).addingTimeInterval(0.001))
        deletions.append(DeletedQuery(id: id, date: date, query: query))
        didEdit()
    }

    // MARK: - Recently deleted

    /// Deleted queries that can still be restored, with the latest first.
    var recentlyDeleted: [DeletedQuery] {
        let now = Date()
        return deletions
            .filter { deletion in
                deletion.isRestorable(at: now) && !queries.contains { $0.id == deletion.id }
            }
            .sorted { $0.date > $1.date }
    }

    func restore(_ deletion: DeletedQuery) {
        guard var query = deletion.query, !queries.contains(where: { $0.id == query.id }) else { return }
        // Sync keeps the query only if it changed after it was deleted.
        query.modified = max(Date(), deletion.date.addingTimeInterval(0.001))
        queries.append(query)
        deletions = deletions.map { $0.id == query.id ? DeletedQuery(id: $0.id, date: $0.date) : $0 }
        didEdit()
    }

    /// Removes deleted queries for good. The records stay, so sync doesn't bring the queries back.
    func forgetDeleted() {
        // Only the listed ones: a restored query must not be deleted again.
        let ids = Set(recentlyDeleted.map(\.id))
        for index in deletions.indices where ids.contains(deletions[index].id) {
            deletions[index] = DeletedQuery(
                id: deletions[index].id,
                date: max(Date(), deletions[index].date.addingTimeInterval(0.001))
            )
        }
        didEdit()
    }

    private func didEdit() {
        save()
        guard syncFolder != nil else { return }
        // Wait for a pause in typing before writing to the cloud folder.
        scheduledSync?.cancel()
        scheduledSync = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled {
                sync()
            }
        }
    }

    private func save() {
        QueryStore.save(queries)
        QueryStore.saveDeletions(deletions)
    }

    // MARK: - Sync

    func startSyncing(with folder: URL) {
        do {
            let bookmark = try folder.bookmarkData(options: .withSecurityScope)
            UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
            setHasSynced(false)
            syncFolder = folder
            lastSynced = nil
            syncError = nil
            sync()
        } catch {
            syncError = error.localizedDescription
        }
    }

    /// Leaves the queries on this Mac and the file in the folder as they are.
    func stopSyncing() {
        scheduledSync?.cancel()
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        setHasSynced(false)
        syncFolder = nil
        lastSynced = nil
        syncError = nil
    }

    func sync() {
        guard let folder = syncFolder else { return }
        guard !isSyncing else {
            needsAnotherSync = true
            return
        }
        isSyncing = true
        let local = SyncDocument(queries: queries, deletions: deletions)
        let isFirst = isFirstSync

        Task {
            let outcome = await Task.detached {
                Result { try QuerySync.exchange(local, in: folder, isFirstSync: isFirst) }
            }.value
            isSyncing = false

            // Ignore the result if the folder was changed while this was running.
            if syncFolder == folder {
                switch outcome {
                case .success(let document):
                    apply(document, isFirst: isFirst)
                    setHasSynced(true)
                    lastSynced = Date()
                    syncError = nil
                case .failure(let error):
                    syncError = error.localizedDescription
                }
            } else {
                needsAnotherSync = true
            }

            if needsAnotherSync {
                needsAnotherSync = false
                sync()
            }
        }
    }

    /// Merges with the current queries, which may have been edited while the sync was running.
    private func apply(_ document: SyncDocument, isFirst: Bool) {
        var current = SyncDocument(queries: queries, deletions: deletions)
        if isFirst {
            current = QuerySync.removingCopies(from: current, of: document)
        }
        let merged = QuerySync.merge(current, document)
        if merged.queries != queries || merged.deletions != deletions {
            queries = merged.queries
            deletions = merged.deletions
            save()
        }
    }

    private func setHasSynced(_ value: Bool) {
        isFirstSync = !value
        UserDefaults.standard.set(value, forKey: Self.hasSyncedKey)
    }

    private func restoreSyncFolder() {
        guard let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        do {
            var isStale = false
            let folder = try URL(
                resolvingBookmarkData: bookmark,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            syncFolder = folder
            if isStale, folder.startAccessingSecurityScopedResource() {
                defer { folder.stopAccessingSecurityScopedResource() }
                if let refreshed = try? folder.bookmarkData(options: .withSecurityScope) {
                    UserDefaults.standard.set(refreshed, forKey: Self.bookmarkKey)
                }
            }
        } catch {
            syncError = "The sync folder can't be found. Choose it again in Settings."
        }
    }
}
