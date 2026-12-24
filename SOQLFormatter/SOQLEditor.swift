//
//  SOQLEditor.swift
//  SOQLFormatter
//

import SwiftUI
import AppKit

/// A text area that colours SOQL. SwiftUI's own editor can't colour text while keeping it plain.
struct SOQLEditor: NSViewRepresentable {
    @Binding var text: String
    let label: String
    var isEditable = true
    /// Shows suggestions from this org while typing, if set.
    var completion: EditorCompletion?
    var org: SchemaOrg?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }

        textView.delegate = context.coordinator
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
        completion?.accept = { [weak textView, weak coordinator = context.coordinator] item in
            if let textView {
                coordinator?.accept(item, in: textView)
            }
        }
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
        private var isAccepting = false
        /// The part of the text that a suggestion replaces.
        private var completionRange: NSRange?
        /// Where the cursor was when the suggestions were shown.
        private var completionCursor: NSRange?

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
            if !isAccepting {
                suggest(in: textView)
            }
        }

        // MARK: - Suggestions

        /// Moving the cursor away closes the list. Typing moves it too, but `textDidChange` then shows a new list.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isShowingNewText, let textView = notification.object as? NSTextView else { return }
            if textView.selectedRange() != completionCursor {
                parent.completion?.hide()
            }
        }

        func textDidEndEditing(_ notification: Notification) {
            parent.completion?.hide()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let completion = parent.completion, completion.isShowing else { return false }
            switch selector {
            case #selector(NSResponder.insertTab(_:)):
                completion.acceptSelection()
            case #selector(NSResponder.insertNewline(_:)):
                // Once the name is typed in full, Return starts a new line as usual.
                if let range = completionRange, NSMaxRange(range) <= textView.string.utf16.count,
                   let item = completion.selectedItem,
                   (textView.string as NSString).substring(with: range).caseInsensitiveCompare(item.text) == .orderedSame {
                    completion.hide()
                    return false
                }
                completion.acceptSelection()
            case #selector(NSResponder.moveDown(_:)):
                completion.move(by: 1)
            case #selector(NSResponder.moveUp(_:)):
                completion.move(by: -1)
            case #selector(NSResponder.cancelOperation(_:)), #selector(NSTextView.complete(_:)):
                completion.hide()
            default:
                return false
            }
            return true
        }

        func accept(_ item: SOQLCompletion.Item, in textView: NSTextView) {
            guard let range = completionRange, NSMaxRange(range) <= textView.string.utf16.count else { return }
            isAccepting = true
            textView.insertText(item.text, replacementRange: range)
            isAccepting = false
            textView.window?.makeFirstResponder(textView)
            // After a lookup such as "Account.", suggest that object's fields.
            if item.text.hasSuffix(".") {
                suggest(in: textView)
            } else {
                parent.completion?.hide()
            }
        }

        private func suggest(in textView: NSTextView) {
            guard let completion = parent.completion else { return }
            let text = textView.string
            let selection = textView.selectedRange()
            guard selection.length == 0, !textView.hasMarkedText(),
                  let cursor = Range(selection, in: text)?.lowerBound,
                  let found = SOQLCompletion(text: text, cursor: cursor, org: parent.org) else {
                completion.hide()
                return
            }
            let range = NSRange(found.range, in: text)
            guard let position = listPosition(for: range, in: textView) else {
                completion.hide()
                return
            }
            completionRange = range
            completionCursor = selection
            completion.show(found.items, at: position)
        }

        /// The point below the start of the range, measured from the top left of the scroll view.
        private func listPosition(for range: NSRange, in textView: NSTextView) -> CGPoint? {
            guard let window = textView.window, let scrollView = textView.enclosingScrollView else { return nil }
            let start = NSRange(location: range.location, length: 0)
            let onScreen = textView.firstRect(forCharacterRange: start, actualRange: nil)
            let rect = scrollView.convert(window.convertFromScreen(onScreen), from: nil)
            let bottom = scrollView.isFlipped ? rect.maxY : scrollView.bounds.height - rect.minY
            return CGPoint(x: rect.minX, y: bottom + 4)
        }

        /// Shows text changed elsewhere, such as by the field list or a suggested fix.
        func show(_ text: String, in textView: NSTextView) {
            isShowingNewText = true
            defer { isShowingNewText = false }
            if let completion = parent.completion, completion.isShowing {
                // SwiftUI is updating the view now, so the list has to close afterwards.
                Task { completion.hide() }
            }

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
