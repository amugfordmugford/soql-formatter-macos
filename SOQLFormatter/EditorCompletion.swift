//
//  EditorCompletion.swift
//  SOQLFormatter
//

import SwiftUI
import Observation

/// The suggestions showing in an editor. The editor fills it in, and the list below draws it.
@Observable
final class EditorCompletion {
    private(set) var items: [SOQLCompletion.Item] = []
    private(set) var selection = 0
    /// Whether the arrow keys have been used, so Return can still start a new line otherwise.
    private(set) var hasMoved = false
    /// Below the start of the word, measured from the editor's top left corner.
    private(set) var position = CGPoint.zero

    /// Set by the editor. Puts the item into the text.
    @ObservationIgnored var accept: (SOQLCompletion.Item) -> Void = { _ in }

    var isShowing: Bool { !items.isEmpty }

    func show(_ items: [SOQLCompletion.Item], at position: CGPoint) {
        self.items = items
        self.position = position
        selection = 0
        hasMoved = false
    }

    func hide() {
        if isShowing {
            items = []
        }
    }

    func move(by offset: Int) {
        guard isShowing else { return }
        selection = (selection + offset + items.count) % items.count
        hasMoved = true
    }

    func acceptSelection() {
        if items.indices.contains(selection) {
            accept(items[selection])
        }
    }
}

/// The list of suggestions under the word being typed.
struct CompletionList: View {
    let completion: EditorCompletion

    private static let width: CGFloat = 320

    var body: some View {
        if completion.isShowing {
            GeometryReader { geometry in
                list
                    .frame(width: Self.width)
                    .offset(
                        x: min(completion.position.x, max(0, geometry.size.width - Self.width)),
                        y: completion.position.y
                    )
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(completion.items.enumerated()), id: \.element.id) { index, item in
                Button {
                    completion.accept(item)
                } label: {
                    row(item, isSelected: index == completion.selection)
                }
                .buttonStyle(.plain)
            }
            Text("Tab to insert, Esc to close")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .padding(4)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor))
        }
        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
    }

    private func row(_ item: SOQLCompletion.Item, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Text(item.text)
                .font(.callout.monospaced())
            Spacer(minLength: 0)
            Text(item.detail)
                .font(.caption)
                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
        }
        .lineLimit(1)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
    }
}
