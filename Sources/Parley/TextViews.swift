import AppKit
import SwiftUI

private func scrolling(_ textView: NSTextView) -> NSScrollView {
    textView.drawsBackground = false
    textView.textContainerInset = .zero
    textView.textContainer?.lineFragmentPadding = 0
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = false
    textView.minSize = .zero
    textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    textView.autoresizingMask = [.width]
    textView.textContainer?.widthTracksTextView = true
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = textView
    return scroll
}

/// Plain-text input with live Markdown styling.
final class EditorTextView: NSTextView {
    var onPasteIntoEmpty: (() -> Void)?
    var onEscape: (() -> Void)?

    /// Always paste plain text, so what you paste is exactly what gets sent.
    override func paste(_ sender: Any?) {
        let wasEmpty = string.allSatisfy(\.isWhitespace)
        pasteAsPlainText(sender)
        if wasEmpty { onPasteIntoEmpty?() }
    }

    /// Esc stops or closes instead of opening the completion list.
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var focusRequest: Int
    var onPasteIntoEmpty: () -> Void
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = EditorTextView(usingTextLayoutManager: false)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = MarkdownStyle.body
        textView.textColor = .white
        textView.insertionPointColor = .white
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.delegate = context.coordinator
        textView.textStorage?.delegate = context.coordinator
        textView.setAccessibilityLabel("Text to translate")
        return scrolling(textView)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? EditorTextView else { return }
        context.coordinator.text = $text
        textView.onPasteIntoEmpty = onPasteIntoEmpty
        textView.onEscape = onEscape
        if textView.string != text { textView.string = text }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var text: Binding<String>
        var focusRequest = 0
        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }

        func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength: Int) {
            guard mask.contains(.editedCharacters) else { return }
            MarkdownStyle.highlight(storage)
        }
    }
}

/// Rendered, selectable translation.
struct MarkdownOutput: NSViewRepresentable {
    var markdown: String
    var follow: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.isEditable = false
        textView.isSelectable = true
        textView.linkTextAttributes = [.foregroundColor: NSColor(red: 0.1, green: 0.38, blue: 0.85, alpha: 1), .cursor: NSCursor.pointingHand]
        textView.setAccessibilityLabel("Translation")
        return scrolling(textView)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView, context.coordinator.last != markdown else { return }
        context.coordinator.last = markdown
        // ponytail: re-renders the whole text per streamed chunk; fine at translation sizes.
        textView.textStorage?.setAttributedString(MarkdownRender.attributed(markdown))
        if follow { textView.scrollToEndOfDocument(nil) }
    }

    final class Coordinator { var last: String? }
}
