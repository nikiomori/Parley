import SwiftUI
#if os(macOS)
import AppKit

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
    var onDropFile: ((URL) -> Void)?

    // A file dropped from Finder is opened for translation, not inserted as its path.
    private func file(_ sender: NSDraggingInfo) -> URL? {
        guard onDropFile != nil else { return nil }
        return (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + [.fileURL] }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        file(sender) != nil ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        file(sender) != nil ? .copy : super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        file(sender) != nil || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = file(sender) else { return super.performDragOperation(sender) }
        onDropFile?(url)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        if let sender, file(sender) != nil { return } // nothing was inserted, so no caret to settle
        super.concludeDragOperation(sender)
    }

    /// Always paste plain text, so what you paste is exactly what gets sent.
    override func paste(_ sender: Any?) {
        let wasEmpty = string.allSatisfy(\.isWhitespace)
        pasteAsPlainText(sender)
        if wasEmpty { onPasteIntoEmpty?() }
    }

    /// Esc stops or closes instead of opening the completion list.
    override func cancelOperation(_ sender: Any?) { onEscape?() }

    /// Box tables are sized to the width: style again when it changes.
    override func setFrameSize(_ newSize: NSSize) {
        let changed = abs(newSize.width - frame.width) >= 1
        super.setFrameSize(newSize)
        if changed, let textStorage, textStorage.length > 0 { MarkdownStyle.highlight(textStorage) }
    }
}

struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var focusRequest: Int
    var onPasteIntoEmpty: () -> Void
    var onEscape: () -> Void
    var onDropFile: (URL) -> Void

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
        textView.updateDragTypeRegistration() // picks up file drops
        return scrolling(textView)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? EditorTextView else { return }
        context.coordinator.text = $text
        textView.onPasteIntoEmpty = onPasteIntoEmpty
        textView.onEscape = onEscape
        textView.onDropFile = onDropFile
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

/// The translation's text: rendered for the view's own width, and again when the width changes,
/// so tables fit the card.
final class OutputTextView: NSTextView {
    var markdown = "" { didSet { if markdown != oldValue { render() } } }
    var onOverflow: (CGFloat) -> Void = { _ in }
    private var renderedWidth: CGFloat = 0

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if abs(newSize.width - renderedWidth) >= 1, !markdown.isEmpty { render() }
    }

    private func render() {
        renderedWidth = frame.width
        let room = frame.width - 2 * (textContainer?.lineFragmentPadding ?? 0) - 2 * textContainerInset.width
        // ponytail: re-renders the whole text per streamed chunk; fine at translation sizes.
        textStorage?.setAttributedString(MarkdownRender.attributed(markdown, width: room > 0 ? room : nil))
        guard let layout = layoutManager, let container = textContainer, let scroll = enclosingScrollView else { return }
        layout.ensureLayout(for: container)
        let overflow = ceil(layout.usedRect(for: container).height) - scroll.contentView.bounds.height
        DispatchQueue.main.async { [onOverflow] in onOverflow(overflow) } // not while SwiftUI is updating views
    }
}

/// Rendered, selectable translation.
struct MarkdownOutput: NSViewRepresentable {
    var markdown: String
    var follow: Bool
    var onOverflow: (CGFloat) -> Void = { _ in }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = OutputTextView(usingTextLayoutManager: false)
        textView.textContainer?.replaceLayoutManager(RuledLayoutManager()) // hairlines between table rows
        textView.isEditable = false
        textView.isSelectable = true
        textView.linkTextAttributes = [.foregroundColor: NSColor(red: 0.1, green: 0.38, blue: 0.85, alpha: 1), .cursor: NSCursor.pointingHand]
        textView.setAccessibilityLabel("Translation")
        return scrolling(textView)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? OutputTextView, textView.markdown != markdown else { return }
        textView.onOverflow = onOverflow
        textView.markdown = markdown
        if follow { textView.scrollToEndOfDocument(nil) }
    }
}
#else
import UIKit

private func bare(_ textView: UITextView) {
    textView.backgroundColor = .clear
    textView.textContainerInset = .zero
    textView.textContainer.lineFragmentPadding = 0
}

/// Plain-text input with live Markdown styling.
final class EditorTextView: UITextView {
    var onPasteIntoEmpty: (() -> Void)?
    var onEscape: (() -> Void)?

    override func paste(_ sender: Any?) {
        let wasEmpty = text.allSatisfy(\.isWhitespace)
        super.paste(sender)
        // ponytail: a paste that arrives late (from another device) isn't there yet, so it waits for the button.
        if wasEmpty, !text.allSatisfy(\.isWhitespace) { onPasteIntoEmpty?() }
    }

    /// Esc on a hardware keyboard stops a translation.
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escape))]
    }

    @objc private func escape() { onEscape?() }

    private var styledWidth: CGFloat = 0

    /// Box tables are sized to the width: style again when it changes.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard abs(bounds.width - styledWidth) >= 1 else { return }
        styledWidth = bounds.width
        if textStorage.length > 0 { MarkdownStyle.highlight(textStorage) }
    }
}

struct MarkdownEditor: UIViewRepresentable {
    @Binding var text: String
    /// The Mac's shelf takes the keyboard as it opens. Here that would raise the on-screen keyboard, so the field waits for a tap.
    var focusRequest: Int
    var onPasteIntoEmpty: () -> Void
    var onEscape: () -> Void
    /// Drops on iPad go through the file button; kept for the shared call.
    var onDropFile: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> EditorTextView {
        let textView = EditorTextView(usingTextLayoutManager: false)
        textView.font = MarkdownStyle.body
        textView.textColor = .white
        textView.tintColor = .white
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.spellCheckingType = .no // as on the Mac; text in another language would be all red
        textView.delegate = context.coordinator
        textView.textStorage.delegate = context.coordinator
        textView.accessibilityLabel = "Text to translate"
        bare(textView)
        return textView
    }

    func updateUIView(_ textView: EditorTextView, context: Context) {
        context.coordinator.text = $text
        textView.onPasteIntoEmpty = onPasteIntoEmpty
        textView.onEscape = onEscape
        if textView.text != text { textView.text = text }
    }

    final class Coordinator: NSObject, UITextViewDelegate, NSTextStorageDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }

        func textViewDidChange(_ textView: UITextView) { text.wrappedValue = textView.text }

        func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorage.EditActions, range: NSRange, changeInLength: Int) {
            guard mask.contains(.editedCharacters) else { return }
            MarkdownStyle.highlight(storage)
        }
    }
}

/// The translation's text: rendered for the view's own width, and again when the width changes.
final class OutputTextView: UITextView {
    var markdown = "" { didSet { if markdown != oldValue { render() } } }
    private var renderedWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        if abs(bounds.width - renderedWidth) >= 1, !markdown.isEmpty { render() }
    }

    private func render() {
        renderedWidth = bounds.width
        attributedText = MarkdownRender.attributed(markdown, width: bounds.width > 0 ? bounds.width : nil)
    }
}

/// Rendered, selectable translation.
struct MarkdownOutput: UIViewRepresentable {
    var markdown: String
    var follow: Bool
    /// The iPad's window doesn't grow; the text scrolls.
    var onOverflow: (CGFloat) -> Void = { _ in }

    func makeUIView(context: Context) -> OutputTextView {
        let textView = OutputTextView(usingTextLayoutManager: false)
        textView.textContainer.replaceLayoutManager(RuledLayoutManager()) // hairlines between table rows
        textView.isEditable = false
        textView.linkTextAttributes = [.foregroundColor: UIColor(red: 0.1, green: 0.38, blue: 0.85, alpha: 1)]
        textView.accessibilityLabel = "Translation"
        bare(textView)
        return textView
    }

    func updateUIView(_ textView: OutputTextView, context: Context) {
        guard textView.markdown != markdown else { return }
        textView.markdown = markdown
        if follow { textView.scrollRangeToVisible(NSRange(location: textView.textStorage.length, length: 0)) }
    }
}
#endif
