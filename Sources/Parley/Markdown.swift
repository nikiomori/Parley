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
    /// How wide one character of the monospaced font is, per point of size.
    private static let monoAdvance = ("0" as NSString).size(withAttributes: [.font: mono]).width / 13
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
    /// Box-drawn and pipe tables, so they line up in the editor as they did in the terminal.
    private static let tableLine = regex(#"^\s*[│┃║|┌├└╭╰┏┣┗╔╠╚+].*[│┃║|┐┤┘╮╯┓┫┛╗╣╝+]\s*$"#)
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
        // Box tables keep their grid: one monospaced size for all of them, small enough that the widest fits.
        var columns = 0
        each(tableLine) { m in columns = max(columns, TextTable.width((text as NSString).substring(with: m.range))) }
        if columns > 0 {
            let container = storage.layoutManagers.first?.textContainers.first
            let room = container.map { $0.size.width - 2 * $0.lineFragmentPadding } ?? 0
            let size = room > 50 && room < 10_000 ? min(13, max(7, floor(room * 0.98 / (CGFloat(columns) * monoAdvance) * 2) / 2)) : 13
            let font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
            each(tableLine) { m in storage.addAttribute(.font, value: font, range: m.range) }
        }
        each(fence) { m in storage.addAttributes([.font: mono, .foregroundColor: quote], range: m.range) }
    }
}

enum MarkdownRender {
    /// Renders Markdown with Foundation's parser. `forDisplay` uses dark ink for the white card;
    /// without it, colours are left to the app the text is pasted into.
    /// `width`: the room the text has, so tables can fit it; nil lays tables out at their natural width.
    static func attributed(_ markdown: String, forDisplay: Bool = true, width: CGFloat? = nil) -> NSAttributedString {
        let ink: NSColor = forDisplay ? MarkdownStyle.paperInk : .textColor
        let quoteInk: NSColor = forDisplay ? MarkdownStyle.paperQuote : .secondaryLabelColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 6
        paragraph.lineHeightMultiple = 1.1
        let base: [NSAttributedString.Key: Any] = [.font: MarkdownStyle.body, .foregroundColor: ink, .paragraphStyle: paragraph]
        // Table rows are one line, cells split by tabs: they line up here and paste into Numbers or Pages as columns.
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
        var lastCell = 0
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
                if let cell {
                    // An empty cell has no run of its own: count tabs from the column, not the run.
                    let sameRow = row == lastRow && lastBlock != nil
                    if !sameRow, lastBlock != nil { out.append(NSAttributedString(string: "\n", attributes: base)) }
                    let tabs = sameRow ? cell - lastCell : cell
                    if tabs > 0 { out.append(NSAttributedString(string: String(repeating: "\t", count: tabs), attributes: attrs)) }
                    lastCell = cell
                    attrs[tableRow] = true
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
            if cell != nil { attrs[tableRow] = true }
            attrs[.font] = font

            if !prefix.isEmpty {
                var prefixAttrs = base
                prefixAttrs[.foregroundColor] = forDisplay ? MarkdownStyle.paperMarker : NSColor.secondaryLabelColor
                out.append(NSAttributedString(string: prefix, attributes: prefixAttrs))
            }
            out.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attrs))
        }
        alignColumns(out, style: tableParagraph, ruled: forDisplay, width: width)
        return out
    }

    /// Marks the characters of table rows while rendering; removed before the text leaves.
    private static let tableRow = NSAttributedString.Key("parley.tableRow")

    /// On a row's line break: draw a hairline under the row this wide. Read by `RuledLayoutManager`.
    nonisolated static let rule = NSAttributedString.Key("parley.rule")

    /// Lays each table out in columns: a column starts just past the widest cell of the one before.
    /// Given the `width` to fit, wide columns give way and their cells wrap inside the column, so a
    /// long cell never pushes the next column off the card. `ruled`: airy rows, a hairline between them.
    private static func alignColumns(_ out: NSMutableAttributedString, style: NSParagraphStyle, ruled: Bool, width: CGFloat?) {
        let text = out.string as NSString
        var tables: [[(text: NSRange, line: NSRange)]] = []
        var rows: [(text: NSRange, line: NSRange)] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, range, enclosing, _ in
            var isRow = false
            if range.length > 0 { out.enumerateAttribute(tableRow, in: range) { value, _, stop in if value != nil { isRow = true; stop.pointee = true } } }
            if isRow { rows.append((range, enclosing)) } else if !rows.isEmpty { tables.append(rows); rows = [] }
        }
        if !rows.isEmpty { tables.append(rows) }

        let gap: CGFloat = 24
        // From the end, so the ranges of the tables before stay valid.
        for rows in tables.reversed() {
            let cells: [[NSAttributedString]] = rows.map { row in
                let line = out.attributedSubstring(from: row.text)
                var parts: [NSAttributedString] = []
                var start = 0
                for (k, unit) in line.string.utf16.enumerated() where unit == 9 { // tab
                    parts.append(line.attributedSubstring(from: NSRange(location: start, length: k - start)))
                    start = k + 1
                }
                parts.append(line.attributedSubstring(from: NSRange(location: start, length: line.length - start)))
                return parts
            }
            let count = cells.map(\.count).max() ?? 0
            let natural = (0..<count).map { c in cells.map { $0.indices.contains(c) ? ceil($0[c].size().width) : 0 }.max() ?? 0 }
            let widths = width.map { fit(natural, into: $0 - gap * CGFloat(count - 1)) } ?? natural

            let aligned = style.mutableCopy() as! NSMutableParagraphStyle
            var x: CGFloat = 0
            aligned.tabStops = widths.dropLast().map { w in
                x += w + gap
                return NSTextTab(textAlignment: .left, location: x)
            }
            func spaced(before: CGFloat, after: CGFloat) -> NSParagraphStyle {
                let p = aligned.mutableCopy() as! NSMutableParagraphStyle
                if ruled { p.paragraphSpacingBefore = before; p.paragraphSpacing = after } else { p.paragraphSpacingBefore = 0 }
                return p
            }
            let tableWidth = widths.reduce(0, +) + gap * CGFloat(count - 1)

            let block = NSMutableAttributedString()
            for (r, row) in cells.enumerated() {
                let tab = row.first.flatMap { $0.length > 0 ? $0.attributes(at: 0, effectiveRange: nil) : nil } ?? [:]
                // Each cell as the lines it takes in its column; the row is as tall as its tallest cell.
                let wrapped = (0..<count).map { c in c < row.count ? (width == nil ? [row[c]] : wrap(row[c], to: widths[c])) : [] }
                let height = max(1, wrapped.map(\.count).max() ?? 1)
                let lastRow = r == cells.count - 1
                for i in 0..<height {
                    let start = block.length
                    for c in 0..<count {
                        if c > 0 { block.append(NSAttributedString(string: "\t", attributes: tab)) }
                        if i < wrapped[c].count { block.append(wrapped[c][i]) }
                    }
                    let first = i == 0, last = i == height - 1
                    let p = spaced(before: first ? 8 : 0, after: last ? (lastRow ? 18 : 8) : 0)
                    let isEnd = lastRow && last
                    if !isEnd || NSMaxRange(rows[r].line) > NSMaxRange(rows[r].text) {
                        var breakAttrs = tab
                        // Under every row but the last, on the line break that ends it.
                        if ruled, last, !lastRow { breakAttrs[rule] = tableWidth }
                        block.append(NSAttributedString(string: "\n", attributes: breakAttrs))
                    }
                    block.addAttribute(.paragraphStyle, value: p, range: NSRange(location: start, length: block.length - start))
                }
            }
            let range = NSRange(location: rows[0].line.location, length: NSMaxRange(rows[rows.count - 1].line) - rows[0].line.location)
            out.replaceCharacters(in: range, with: block)
        }
        out.removeAttribute(tableRow, range: NSRange(location: 0, length: out.length))
    }

    /// Column widths that fit `room`: narrow columns keep their width, the wide ones share what's left
    /// in proportion to how wide they'd like to be.
    static func fit(_ natural: [CGFloat], into room: CGFloat) -> [CGFloat] {
        guard natural.reduce(0, +) > room, room > 0, !natural.isEmpty else { return natural }
        var widths = natural
        var open = Set(natural.indices)
        while true {
            let left = room - widths.indices.filter { !open.contains($0) }.map { widths[$0] }.reduce(0, +)
            let want = open.map { natural[$0] }.reduce(0, +)
            // A column that wants no more than an equal share keeps its width and leaves the rest to the others.
            let settled = open.filter { natural[$0] <= left / CGFloat(open.count) }
            if settled.isEmpty || settled.count == open.count {
                for c in open { widths[c] = floor(max(40, left * natural[c] / want)) }
                return widths
            }
            for c in settled { widths[c] = natural[c]; open.remove(c) }
        }
    }

    /// A cell's text broken into lines no wider than `width`, at spaces. A single word wider than that stays whole.
    private static func wrap(_ cell: NSAttributedString, to width: CGFloat) -> [NSAttributedString] {
        guard cell.size().width > width else { return [cell] }
        let ns = cell.string as NSString
        var lines: [NSAttributedString] = []
        var start = 0
        var lastSpace: Int?
        var k = 0
        while k <= ns.length {
            let atEnd = k == ns.length
            if atEnd || ns.character(at: k) == 32 {
                let candidate = cell.attributedSubstring(from: NSRange(location: start, length: k - start))
                if candidate.size().width > width, let space = lastSpace {
                    lines.append(cell.attributedSubstring(from: NSRange(location: start, length: space - start)))
                    start = space + 1
                    lastSpace = nil
                    continue // measure this word again on the new line
                }
                if atEnd { lines.append(candidate); break }
                lastSpace = k
            }
            k += 1
        }
        return lines
    }
}

/// Lays out text as usual, then draws the hairlines under table rows that `MarkdownRender.rule` marks.
nonisolated final class RuledLayoutManager: NSLayoutManager {
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        #if os(macOS)
        let context = NSGraphicsContext.current?.cgContext
        #else
        let context = UIGraphicsGetCurrentContext()
        #endif
        guard let context else { return }
        context.setFillColor(CGColor(gray: 0.88, alpha: 1)) // the hairline, on the white card
        enumerateLineFragments(forGlyphRange: glyphsToShow) { rect, _, container, glyphs, _ in
            let chars = self.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            guard chars.length > 0, let width = storage.attribute(MarkdownRender.rule, at: NSMaxRange(chars) - 1, effectiveRange: nil) as? CGFloat else { return }
            context.fill(CGRect(x: origin.x + rect.minX + container.lineFragmentPadding, y: origin.y + rect.maxY - 1, width: width, height: 1))
        }
    }
}

enum Clipboard {
    #if os(macOS)
    static func copyPlain(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    /// Rich text for Mail, Notes and Pages, with the Markdown source (or `plain`) as the plain-text flavour.
    static func copyRich(_ markdown: String, plain: String? = nil) {
        let rich = MarkdownRender.attributed(markdown, forDisplay: false)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let rtf = rich.rtf(from: NSRange(location: 0, length: rich.length)) {
            pasteboard.setData(rtf, forType: .rtf)
        }
        pasteboard.setString(plain ?? markdown, forType: .string)
    }
    #else
    static func copyPlain(_ string: String) { UIPasteboard.general.string = string }

    static func copyRich(_ markdown: String, plain: String? = nil) {
        let rich = NSMutableAttributedString(attributedString: MarkdownRender.attributed(markdown, forDisplay: false))
        let all = NSRange(location: 0, length: rich.length)
        // UIKit's colours would be written out as they look right now, light or dark; none leaves them to the other app.
        rich.removeAttribute(.foregroundColor, range: all)
        rich.removeAttribute(.backgroundColor, range: all)
        var item: [String: Any] = [UTType.utf8PlainText.identifier: plain ?? markdown]
        item[UTType.rtf.identifier] = try? rich.data(from: all, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        UIPasteboard.general.items = [item]
    }
    #endif
}
