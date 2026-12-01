#if os(macOS)
import AppKit
#else
import UIKit
import UniformTypeIdentifiers

// The styling is written against AppKit's names; UIKit's fonts and colours take the same calls.
typealias NSFont = UIFont
typealias NSColor = UIColor
extension UIColor {
    static var textColor: UIColor { .label }
    static var secondaryLabelColor: UIColor { .secondaryLabel }
}
#endif

private extension NSFont {
    var bold: NSFont {
        #if os(macOS)
        NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask)
        #else
        adding(.traitBold)
        #endif
    }

    var italic: NSFont {
        #if os(macOS)
        NSFontManager.shared.convert(self, toHaveTrait: .italicFontMask)
        #else
        adding(.traitItalic)
        #endif
    }

    #if !os(macOS)
    func adding(_ trait: UIFontDescriptor.SymbolicTraits) -> UIFont {
        fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(trait)).map { UIFont(descriptor: $0, size: 0) } ?? self
    }
    #endif
}

/// Markdown in both directions, with no dependencies:
/// the input is styled in place (markers stay visible), the output is rendered.
enum MarkdownStyle {
    static let body = NSFont.systemFont(ofSize: 15)
    static let mono = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let marker = NSColor(white: 0.45, alpha: 1)
    static let quote = NSColor(white: 0.74, alpha: 1)
    static let codeBackground = NSColor(white: 0.17, alpha: 1)
    /// The translation is shown on a white card: dark ink, the same roles.
    static let paperInk = NSColor(white: 0.04, alpha: 1)
    static let paperMarker = NSColor(white: 0.5, alpha: 1)
    static let paperQuote = NSColor(white: 0.36, alpha: 1)
    static let paperCode = NSColor(white: 0.94, alpha: 1)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
    }

    private static let heading = regex(#"^(#{1,6} )(.*)$"#)
    private static let bold = regex(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italic = regex(#"(?<![*_\w])([*_])(?=\S)([^*_\n]+?)(?<=\S)\1(?![*_\w])"#)
    private static let code = regex(#"`[^`\n]+`"#)
    private static let quoteLine = regex(#"^> .*$"#)
    private static let listMarker = regex(#"^\s*([-*+]|\d+\.) (\[[ x]\] )?"#)
    private static let fence = try! NSRegularExpression(pattern: #"^```.*?^```"#, options: [.anchorsMatchLines, .dotMatchesLineSeparators])

    /// Restyles the whole input. ponytail: full pass per edit; fine for translator-sized text, go incremental if it ever lags.
    static func highlight(_ storage: NSTextStorage) {
        let full = NSRange(location: 0, length: storage.length)
        let text = storage.string
        storage.setAttributes([.font: body, .foregroundColor: NSColor.white], range: full)

        func each(_ re: NSRegularExpression, _ apply: (NSTextCheckingResult) -> Void) {
            re.enumerateMatches(in: text, range: full) { match, _, _ in if let match { apply(match) } }
        }
        func restyle(_ range: NSRange, _ change: (NSFont) -> NSFont) {
            storage.enumerateAttribute(.font, in: range) { value, sub, _ in
                storage.addAttribute(.font, value: change((value as? NSFont) ?? body), range: sub)
            }
        }
        func dimEnds(_ range: NSRange, _ length: Int) {
            storage.addAttribute(.foregroundColor, value: marker, range: NSRange(location: range.location, length: length))
            storage.addAttribute(.foregroundColor, value: marker, range: NSRange(location: NSMaxRange(range) - length, length: length))
        }

        each(heading) { m in
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: 17, weight: .bold), range: m.range)
            storage.addAttribute(.foregroundColor, value: marker, range: m.range(at: 1))
        }
        each(bold) { m in restyle(m.range, \.bold); dimEnds(m.range, 2) }
        each(italic) { m in restyle(m.range, \.italic); dimEnds(m.range, 1) }
        each(quoteLine) { m in
            storage.addAttribute(.foregroundColor, value: quote, range: m.range)
            storage.addAttribute(.foregroundColor, value: marker, range: NSRange(location: m.range.location, length: 1))
        }
        each(listMarker) { m in storage.addAttribute(.foregroundColor, value: marker, range: m.range) }
        each(code) { m in
            storage.addAttributes([.font: mono, .backgroundColor: codeBackground], range: m.range)
            dimEnds(m.range, 1)
        }
        each(fence) { m in storage.addAttributes([.font: mono, .foregroundColor: quote], range: m.range) }
    }
}

enum MarkdownRender {
    /// Renders Markdown with Foundation's parser. `forDisplay` uses dark ink for the white card;
    /// without it, colours are left to the app the text is pasted into.
    static func attributed(_ markdown: String, forDisplay: Bool = true) -> NSAttributedString {
        let ink: NSColor = forDisplay ? MarkdownStyle.paperInk : .textColor
        let quoteInk: NSColor = forDisplay ? MarkdownStyle.paperQuote : .secondaryLabelColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 6
        paragraph.lineHeightMultiple = 1.1
        let base: [NSAttributedString.Key: Any] = [.font: MarkdownStyle.body, .foregroundColor: ink, .paragraphStyle: paragraph]
        // Table rows are one line, cells split by tabs: they line up here and paste into Numbers or Pages as columns.
        // ponytail: fixed-width columns; a long cell pushes the rest of its row along.
        let tableParagraph = paragraph.mutableCopy() as! NSMutableParagraphStyle
        tableParagraph.tabStops = []
        tableParagraph.defaultTabInterval = 140

        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: markdown, options: options) else {
            return NSAttributedString(string: markdown, attributes: base)
        }

        let out = NSMutableAttributedString()
        var lastBlock: Int?
        var lastRow: Int?
        for run in parsed.runs {
            var attrs = base
            var font = MarkdownStyle.body
            var prefix = ""
            let components = run.presentationIntent?.components ?? []
            let block = components.first?.identity
            var cell: Int?
            var row: Int?

            for component in components {
                switch component.kind {
                case .tableCell(let column):
                    cell = column
                    attrs[.paragraphStyle] = tableParagraph
                case .tableHeaderRow:
                    row = component.identity
                    font = font.bold
                case .tableRow:
                    row = component.identity
                case .header(let level):
                    font = .systemFont(ofSize: level == 1 ? 21 : level == 2 ? 19 : 17, weight: .bold)
                case .codeBlock:
                    font = MarkdownStyle.mono
                    attrs[.backgroundColor] = MarkdownStyle.paperCode
                case .blockQuote:
                    attrs[.foregroundColor] = quoteInk
                default:
                    break
                }
            }
            if block != lastBlock {
                if let cell, cell > 0, row == lastRow {
                    out.append(NSAttributedString(string: "\t", attributes: attrs))
                } else if lastBlock != nil {
                    out.append(NSAttributedString(string: "\n", attributes: base))
                }
                lastRow = row
                let lists = components.filter { if case .orderedList = $0.kind { true } else if case .unorderedList = $0.kind { true } else { false } }
                if let item = components.first(where: { if case .listItem = $0.kind { true } else { false } }),
                   case .listItem(let ordinal) = item.kind {
                    let indent = String(repeating: "    ", count: max(0, lists.count - 1))
                    let ordered = lists.first.map { if case .orderedList = $0.kind { true } else { false } } ?? false
                    prefix = indent + (ordered ? "\(ordinal). " : "•  ")
                }
                lastBlock = block
            }

            if let inline = run.inlinePresentationIntent {
                if inline.contains(.code) {
                    font = MarkdownStyle.mono
                    attrs[.backgroundColor] = MarkdownStyle.paperCode
                }
                if inline.contains(.stronglyEmphasized) { font = font.bold }
                if inline.contains(.emphasized) { font = font.italic }
                if inline.contains(.strikethrough) { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            }
            if let link = run.link { attrs[.link] = link }
            attrs[.font] = font

            if !prefix.isEmpty {
                var prefixAttrs = base
                prefixAttrs[.foregroundColor] = forDisplay ? MarkdownStyle.paperMarker : NSColor.secondaryLabelColor
                out.append(NSAttributedString(string: prefix, attributes: prefixAttrs))
            }
            out.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attrs))
        }
        return out
    }
}

enum Clipboard {
    #if os(macOS)
    static func copyPlain(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    /// Rich text for Mail, Notes and Pages, with the Markdown source as the plain-text flavour.
    static func copyRich(_ markdown: String) {
        let rich = MarkdownRender.attributed(markdown, forDisplay: false)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let rtf = rich.rtf(from: NSRange(location: 0, length: rich.length)) {
            pasteboard.setData(rtf, forType: .rtf)
        }
        pasteboard.setString(markdown, forType: .string)
    }
    #else
    static func copyPlain(_ string: String) { UIPasteboard.general.string = string }

    static func copyRich(_ markdown: String) {
        let rich = NSMutableAttributedString(attributedString: MarkdownRender.attributed(markdown, forDisplay: false))
        let all = NSRange(location: 0, length: rich.length)
        // UIKit's colours would be written out as they look right now, light or dark; none leaves them to the other app.
        rich.removeAttribute(.foregroundColor, range: all)
        rich.removeAttribute(.backgroundColor, range: all)
        var item: [String: Any] = [UTType.utf8PlainText.identifier: markdown]
        item[UTType.rtf.identifier] = try? rich.data(from: all, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        UIPasteboard.general.items = [item]
    }
    #endif
}
