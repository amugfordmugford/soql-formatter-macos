//
//  SuggestionView.swift
//  SOQLFormatter
//

import SwiftUI

/// Shows the corrected template, with additions in green and removals crossed out in red.
struct SuggestionView: View {
    let suggestion: SOQLSuggestion
    let apply: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(marked)
                .font(.system(.body, design: .monospaced))
                .lineLimit(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Suggested fix: \(suggestion.fixedText)")
            Button("Apply Fix", action: apply)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Use the corrected query (⌘↩)")
        }
        .padding(10)
        .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var marked: AttributedString {
        var result = AttributedString()
        for segment in suggestion.segments {
            var part = AttributedString(segment.text)
            switch segment.change {
            case .same:
                break
            case .added:
                part.swiftUI.foregroundColor = Color.green
                part.swiftUI.backgroundColor = Color.green.opacity(0.2)
                part.swiftUI.underlineStyle = Text.LineStyle.single
            case .removed:
                part.swiftUI.foregroundColor = Color.red
                part.swiftUI.strikethroughStyle = Text.LineStyle.single
            }
            result += part
        }
        return result
    }
}
