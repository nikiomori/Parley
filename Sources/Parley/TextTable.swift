import Foundation

/// Tables drawn with box characters, as terminals and CLIs print them (┌─┬─┐ │ ├─┼─┤, or +---+ |).
/// The model gets them as Markdown tables, which it keeps reliably; the translation goes back to boxes.
nonisolated enum TextTable {
    private static let unicodeBars: Set<Character> = ["│", "┃", "║"]

    /// A rule line: only box-drawing characters (or + - = :), with something horizontal in it.
    private static func isBorder(_ line: Substring) -> Bool {
        guard let first = line.first, !unicodeBars.contains(first), first != "|" else { return false }
        return line.unicodeScalars.allSatisfy { (0x2500...0x257F).contains($0.value) || "+-=:".unicodeScalars.contains($0) }
            && line.contains { "─━═-╌╍┄┅".contains($0) }
    }

    private static func isRow(_ line: Substring) -> Bool {
        guard let first = line.first else { return false }
        return unicodeBars.contains(first) || first == "|"
    }

    /// Box tables in `text` as Markdown tables; everything else as it was.
    static func markdown(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var out: [String] = []
        var i = 0
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)[...]
            guard isBorder(trimmed) else { out.append(lines[i]); i += 1; continue }
            var j = i
            var block: [Substring] = []
            while j < lines.count {
                let line = lines[j].trimmingCharacters(in: .whitespaces)[...]
                guard isBorder(line) || isRow(line) else { break }
                block.append(line)
                j += 1
            }
            guard let table = table(block) else { out.append(lines[i]); i += 1; continue }
            // A Markdown table needs a line of its own above and below.
            if let last = out.last, !last.allSatisfy(\.isWhitespace) { out.append("") }
            out.append(contentsOf: table)
            if j < lines.count, !lines[j].allSatisfy(\.isWhitespace) { out.append("") }
            i = j
        }
        return out.joined(separator: "\n")
    }

    /// One box block as Markdown lines. The first row is the header, as a Markdown table needs one.
    private static func table(_ block: [Substring]) -> [String]? {
        let unicode = block.first.map { $0.unicodeScalars.contains { (0x2500...0x257F).contains($0.value) } } ?? false
        let bars: Set<Character> = unicode ? unicodeBars : ["|"]
        func cells(_ line: Substring) -> [String] {
            var parts = line.split(omittingEmptySubsequences: false) { bars.contains($0) }
            if parts.first?.allSatisfy(\.isWhitespace) == true { parts.removeFirst() }
            if parts.last?.allSatisfy(\.isWhitespace) == true { parts.removeLast() }
            return parts.map { $0.trimmingCharacters(in: .whitespaces) }
        }
        // Rules between every row mean a row can run over several lines (wrapped cells).
        let rules = block.dropFirst().dropLast().filter(isBorder).count
        var rows: [[String]] = []
        var current: [[String]] = []
        func close() {
            guard !current.isEmpty else { return }
            let width = current.map(\.count).max() ?? 0
            rows.append((0..<width).map { c in current.compactMap { $0.indices.contains(c) ? $0[c] : nil }.filter { !$0.isEmpty }.joined(separator: " ") })
            current = []
        }
        for line in block {
            if isBorder(line) { close(); continue }
            current.append(cells(line))
            if rules < 2 { close() }
        }
        close()
        guard !rows.isEmpty else { return nil }
        let width = rows.map(\.count).max() ?? 0
        guard width > 0 else { return nil }
        func line(_ row: [String]) -> String {
            let padded = row + Array(repeating: "", count: width - row.count)
            return "| " + padded.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
        }
        return [line(rows[0]), "|" + String(repeating: "---|", count: width)] + rows.dropFirst().map(line)
    }

    private static let separator = try! NSRegularExpression(pattern: #"^\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?$"#)

    /// Markdown tables in `text` drawn as boxes: header centred, a rule between rows.
    static func boxes(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var out: [String] = []
        var i = 0
        func isPipe(_ k: Int) -> Bool { k < lines.count && lines[k].trimmingCharacters(in: .whitespaces).hasPrefix("|") }
        while i < lines.count {
            let next = i + 1 < lines.count ? lines[i + 1].trimmingCharacters(in: .whitespaces) : ""
            guard isPipe(i), separator.firstMatch(in: next, range: NSRange(next.startIndex..., in: next)) != nil else {
                out.append(lines[i]); i += 1; continue
            }
            var rows = [cells(lines[i])]
            var j = i + 2
            while isPipe(j) { rows.append(cells(lines[j])); j += 1 }
            out.append(contentsOf: draw(rows))
            i = j
        }
        return out.joined(separator: "\n")
    }

    /// A Markdown row's cells, split at pipes that aren't escaped.
    private static func cells(_ line: String) -> [String] {
        var cells: [String] = []
        var cell = ""
        var escaped = false
        for ch in line.trimmingCharacters(in: .whitespaces) {
            if escaped { cell.append(ch); escaped = false }
            else if ch == "\\" { escaped = true }
            else if ch == "|" { cells.append(cell); cell = "" }
            else { cell.append(ch) }
        }
        if escaped { cell.append("\\") }
        cells.append(cell)
        if cells.first?.allSatisfy(\.isWhitespace) == true { cells.removeFirst() }
        if cells.last?.allSatisfy(\.isWhitespace) == true { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func draw(_ rows: [[String]]) -> [String] {
        let count = rows.map(\.count).max() ?? 0
        let rows = rows.map { $0 + Array(repeating: "", count: count - $0.count) }
        let widths = (0..<count).map { c in max(1, rows.map { width($0[c]) }.max() ?? 1) }
        func rule(_ l: String, _ m: String, _ r: String) -> String {
            l + widths.map { String(repeating: "─", count: $0 + 2) }.joined(separator: m) + r
        }
        func row(_ cells: [String], centred: Bool) -> String {
            "│" + zip(cells, widths).map { cell, w in
                let room = w - width(cell)
                let left = centred ? room / 2 : 0
                return " " + String(repeating: " ", count: left) + cell + String(repeating: " ", count: room - left) + " "
            }.joined(separator: "│") + "│"
        }
        var out = [rule("┌", "┬", "┐")]
        for (k, cells) in rows.enumerated() {
            if k > 0 { out.append(rule("├", "┼", "┤")) }
            out.append(row(cells, centred: k == 0))
        }
        out.append(rule("└", "┴", "┘"))
        return out
    }

    /// Columns a string takes in a terminal: East Asian wide characters and emoji take two, marks none.
    /// ponytail: a range table, not full wcwidth; rare scripts may come out one column off.
    static func width(_ s: String) -> Int {
        s.unicodeScalars.reduce(0) { n, u in
            let v = u.value
            if [.nonspacingMark, .enclosingMark, .format].contains(u.properties.generalCategory) || (0xFE00...0xFE0F).contains(v) { return n }
            let wide = (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v)
                || (0xF900...0xFAFF).contains(v) || (0xFE30...0xFE4F).contains(v) || (0xFF00...0xFF60).contains(v)
                || (0xFFE0...0xFFE6).contains(v) || (0x1F300...0x1FAFF).contains(v) || (0x20000...0x3FFFD).contains(v)
            return n + (wide ? 2 : 1)
        }
    }
}
