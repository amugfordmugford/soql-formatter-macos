//
//  MissingValuesView.swift
//  SOQLFormatter
//

import SwiftUI
import AppKit

/// Compares pasted query results with the query's values.
struct MissingValuesView: View {
    let values: [String]
    let style: ValueStyle
    /// The field the query matches values against, and whether the query also returns it.
    let fieldName: String?
    let isFieldSelected: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var results = ""
    @State private var missing: [String] = []
    @State private var didCopy = false

    private var hasResults: Bool {
        results.contains { !$0.isWhitespace }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find Missing Values")
                .font(.headline)
            Text("Run the query in Salesforce, then paste its results here to see which values weren't returned.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let fieldName, !isFieldSelected {
                Label("The query doesn't return \(fieldName), so its values won't be in the results. Add it to SELECT first.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 16) {
                pane("Results", text: $results)
                pane("Missing", text: .constant(hasResults ? missing.joined(separator: "\n") : ""))
            }
            Text(summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(didCopy ? "Copied" : "Copy Missing", action: copy)
                    .disabled(!hasResults || missing.isEmpty)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 680, height: 460)
        .onChange(of: results) {
            missing = ResultComparison.missing(values, from: results, style: style)
            didCopy = false
        }
    }

    private var summary: String {
        guard hasResults else { return "You can paste a CSV, a table from the Salesforce CLI, or cells from a spreadsheet." }
        if missing.isEmpty {
            return values.count == 1 ? "The value was returned." : "All \(values.count.formatted()) values were returned."
        }
        if missing.count == values.count {
            return "None of the values are in these results. Check that they include the \(fieldName ?? "filter") column."
        }
        return "\(missing.count.formatted()) of \(values.count.formatted()) values weren't returned."
    }

    private func pane(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.bold())
            TextEditor(text: text)
                .editorStyle()
                .accessibilityLabel(title)
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        didCopy = NSPasteboard.general.setString(missing.joined(separator: "\n"), forType: .string)
    }
}
