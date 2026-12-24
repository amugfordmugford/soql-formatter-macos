//
//  RecentlyDeletedView.swift
//  SOQLFormatter
//

import SwiftUI

/// Lists deleted queries that can still be restored.
struct RecentlyDeletedView: View {
    let library: QueryLibrary
    let didRestore: (SavedQuery) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDeleteAll = false

    var body: some View {
        let deleted = library.recentlyDeleted

        VStack(alignment: .leading, spacing: 12) {
            Text("Recently Deleted")
                .font(.headline)
            Text("Queries are kept for \(DeletedQuery.daysKept) days after you delete them.")
                .foregroundStyle(.secondary)
            if deleted.isEmpty {
                ContentUnavailableView("No Deleted Queries", systemImage: "trash")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(deleted) { item in
                    row(item)
                }
            }
            HStack {
                Button("Delete All…") { isConfirmingDeleteAll = true }
                    .disabled(deleted.isEmpty)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460, height: 380)
        .confirmationDialog("Delete these queries for good?", isPresented: $isConfirmingDeleteAll) {
            Button("Delete All", role: .destructive) { library.forgetDeleted() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This can't be undone. If sync is on, they're removed from your other Macs too.")
        }
    }

    @ViewBuilder
    private func row(_ item: DeletedQuery) -> some View {
        if let query = item.query {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(query.name)
                    Text("Deleted \(item.date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer()
                Button("Restore") {
                    library.restore(item)
                    didRestore(query)
                }
            }
            .padding(.vertical, 2)
            .help(query.query)
        }
    }
}
