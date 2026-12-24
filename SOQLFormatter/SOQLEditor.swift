//
//  SOQLEditor.swift
//  SOQLFormatter
//

import SwiftUI
import AppKit

/// A text area that colours SOQL. SwiftUI's own editor can't colour text while keeping it plain.
struct SOQLEditor: NSViewRepresentable {
    static let templateIdentifier = NSUserInterfaceItemIdentifier("template")

    @Binding var text: String
    let label: String
    var identifier: NSUserInterfaceItemIdentifier?
    var isEditable = true

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }

        textView.delegate = context.coordinator
        textView.identifier = identifier
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = isEditable
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.setAccessibilityLabel(label)
        textView.string = text
        context.coordinator.colour(textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        context.coordinator.show(text, in: textView)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SOQLEditor
        private let history = UndoManager()
        private var isShowingNewText = false

        /// Colouring a very long result would slow down typing.
        private static let colourLimit = 50_000

        init(_ parent: SOQLEditor) {
            self.parent = parent
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            history
        }

        func textDidChange(_ notification: Notification) {
            guard !isShowingNewText, let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            colour(textView)
        }

        /// Shows text changed elsewhere, such as by the field list or a suggested fix.
        func show(_ text: String, in textView: NSTextView) {
            isShowingNewText = true
            defer { isShowingNewText = false }

            guard parent.isEditable else {
                textView.string = text
                colour(textView)
                return
            }
            // Replacing only the part that changed keeps the cursor in place, and going through
            // the text view lets Undo reverse it.
            let old = textView.string
            let start = old.commonPrefix(with: text)
            let oldRest = old.dropFirst(start.count)
            let newRest = text.dropFirst(start.count)
            let endCount = zip(oldRest.reversed(), newRest.reversed()).prefix { $0 == $1 }.count
            let removed = oldRest.dropLast(endCount)
            let added = String(newRest.dropLast(endCount))
            let range = NSRange(location: start.utf16.count, length: removed.utf16.count)
            if textView.shouldChangeText(in: range, replacementString: added) {
                textView.textStorage?.replaceCharacters(in: range, with: added)
                textView.didChangeText()
            }
            colour(textView)
        }

        func colour(_ textView: NSTextView) {
            // Leave text alone while an input method is still composing it.
            guard let storage = textView.textStorage, !textView.hasMarkedText() else { return }
            var text = textView.string
            text.makeContiguousUTF8()
            let base: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
                .foregroundColor: NSColor.labelColor
            ]
            storage.beginEditing()
            storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
            if storage.length <= Self.colourLimit {
                for span in SOQLHighlighter.spans(in: text) {
                    storage.addAttribute(.foregroundColor, value: span.kind.colour, range: NSRange(span.range, in: text))
                }
            }
            storage.endEditing()
            textView.typingAttributes = base
        }
    }
}

private extension SOQLHighlighter.Kind {
    var colour: NSColor {
        switch self {
        case .keyword: Self.keywordColour
        case .object: Self.objectColour
        case .field: Self.fieldColour
        case .value: Self.valueColour
        case .placeholder: Self.placeholderColour
        }
    }

    private static let keywordColour = adaptive(light: 0xC41A16, dark: 0xFF5F56)
    private static let objectColour = adaptive(light: 0xA626A4, dark: 0xF25CE0)
    private static let fieldColour = adaptive(light: 0x006C8C, dark: 0x6FDCEB)
    private static let valueColour = adaptive(light: 0x1B7F2A, dark: 0x32D158)
    private static let placeholderColour = adaptive(light: 0xA85500, dark: 0xFFB340)

    /// Darker shades on a light background, so the text stays readable in both modes.
    /// AppKit can ask for these colours from any thread.
    nonisolated private static func adaptive(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }
}
