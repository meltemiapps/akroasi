/// Turns show notes (HTML or plain text) into readable plain text, for platforms without WebKit (tvOS).
///
/// Pure Swift, no regular expressions or Apple-only APIs, so it behaves the same on Linux:
/// - tags are removed; `<script>`/`<style>` content and comments are dropped
/// - entities are decoded (named, decimal and hex) by `HTMLEntities`
/// - `<br>` becomes a line break; `<p>`, `<div>`, headings, `<blockquote>`, `<ul>`/`<ol>` become paragraph breaks
/// - `<li>` becomes a line starting with "• "
/// - runs of whitespace collapse to one space; link text is kept, the address is not
/// Text with no tags at all keeps its own line breaks (one newline = line break, a blank line = paragraph).
public enum HTMLText {
    public static func plainText(_ html: String) -> String {
        var w = Writer(preserveNewlines: !looksLikeHTML(html))
        let chars = Array(html)
        var i = 0
        var text: [Character] = []

        func flushText() {
            guard !text.isEmpty else { return }
            w.write(HTMLEntities.decode(String(text)))
            text.removeAll(keepingCapacity: true)
        }

        while i < chars.count {
            let c = chars[i]
            guard c == "<", let tag = Tag.parse(chars, at: i) else {
                text.append(c); i += 1; continue
            }
            flushText()
            i = tag.end
            switch tag.kind {
            case .comment, .declaration:
                break
            case let .element(name, closing):
                if !closing, name == "script" || name == "style" {
                    i = skipRawText(chars, from: i, until: name)
                    continue
                }
                w.handle(element: name, closing: closing)
            }
        }
        flushText()
        return w.result()
    }

    /// True when the string contains something shaped like a tag: `<a…`, `</…` or `<!…`.
    static func looksLikeHTML(_ s: String) -> Bool {
        let chars = Array(s)
        for i in chars.indices where chars[i] == "<" && i + 1 < chars.count {
            let n = chars[i + 1]
            if n.isASCIILetter || n == "/" || n == "!" { return true }
        }
        return false
    }

    /// Index just past `</name …>`, or the end of the input when it never closes.
    private static func skipRawText(_ chars: [Character], from start: Int, until name: String) -> Int {
        let closer = Array("</" + name)
        var i = start
        while i + closer.count <= chars.count {
            if chars[i] == "<", zip(closer, chars[i..<i + closer.count]).allSatisfy({ $0 == $1.lowercasedASCII }) {
                var j = i + closer.count
                while j < chars.count, chars[j] != ">" { j += 1 }
                return min(j + 1, chars.count)
            }
            i += 1
        }
        return chars.count
    }

    // MARK: Tags

    private struct Tag {
        enum Kind { case element(String, closing: Bool), comment, declaration }
        let kind: Kind
        let end: Int // index just past the tag

        /// Parses a tag starting at `chars[start] == "<"`. Returns nil when `<` is just text (as in "a < b").
        static func parse(_ chars: [Character], at start: Int) -> Tag? {
            var i = start + 1
            guard i < chars.count else { return nil }
            if chars[i] == "!" {
                if i + 2 < chars.count, chars[i + 1] == "-", chars[i + 2] == "-" {
                    var j = i + 3
                    while j + 2 < chars.count, !(chars[j] == "-" && chars[j + 1] == "-" && chars[j + 2] == ">") { j += 1 }
                    return Tag(kind: .comment, end: min(j + 3, chars.count))
                }
                return Tag(kind: .declaration, end: closeBracket(chars, from: i))
            }
            if chars[i] == "?" { return Tag(kind: .declaration, end: closeBracket(chars, from: i)) }
            var closing = false
            if chars[i] == "/" { closing = true; i += 1 }
            var name = ""
            while i < chars.count, chars[i].isASCIILetter || chars[i].isASCIIDigit {
                name.append(chars[i].lowercasedASCII); i += 1
            }
            guard !name.isEmpty, name.first!.isASCIILetter else { return nil }
            return Tag(kind: .element(name, closing: closing), end: closeBracket(chars, from: i))
        }

        /// Index past the `>` that closes the tag, skipping `>` inside quoted attribute values.
        private static func closeBracket(_ chars: [Character], from start: Int) -> Int {
            var quote: Character?
            var i = start
            while i < chars.count {
                let c = chars[i]
                if let q = quote { if c == q { quote = nil } }
                else if c == "\"" || c == "'" { quote = c }
                else if c == ">" { return i + 1 }
                i += 1
            }
            return chars.count
        }
    }

    // MARK: Output

    private struct Writer {
        let preserveNewlines: Bool
        private var out = ""
        /// Line breaks owed before the next visible text: 0, 1 (line) or 2 (paragraph).
        private var pendingBreaks = 0
        private var pendingSpace = false
        private var pendingPrefix = ""

        init(preserveNewlines: Bool) { self.preserveNewlines = preserveNewlines }

        private static let paragraphElements: Set<String> = [
            "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "ul", "ol", "table", "pre",
            "section", "article", "header", "footer", "figure", "hr", "dl"
        ]
        private static let lineElements: Set<String> = ["tr", "dt", "dd"]

        mutating func handle(element name: String, closing: Bool) {
            if name == "br" { lineBreak(1); return }
            if name == "li" {
                lineBreak(1)
                if !closing { pendingPrefix = "• " }
                return
            }
            if Self.paragraphElements.contains(name) { lineBreak(2); return }
            if Self.lineElements.contains(name) { lineBreak(1); return }
            if name == "td" || name == "th" { pendingSpace = true }
        }

        mutating func write(_ text: String) {
            var newlines = 0
            for c in text {
                if c.isWhitespace || c == "\u{00A0}" {
                    if preserveNewlines, c.isNewline { newlines += 1 }
                    pendingSpace = true
                    continue
                }
                if newlines > 0 { lineBreak(min(newlines, 2)); newlines = 0 }
                emit(c)
            }
            if newlines > 0 { lineBreak(min(newlines, 2)) }
        }

        private mutating func lineBreak(_ n: Int) {
            pendingBreaks = max(pendingBreaks, n)
            pendingSpace = false
        }

        private mutating func emit(_ c: Character) {
            if out.isEmpty {
                out += pendingPrefix
            } else if pendingBreaks > 0 {
                out += String(repeating: "\n", count: pendingBreaks) + pendingPrefix
            } else if pendingSpace {
                out.append(" ")
            }
            pendingBreaks = 0
            pendingSpace = false
            pendingPrefix = ""
            out.append(c)
        }

        func result() -> String { out }
    }
}

private extension Character {
    var isASCIILetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
    var lowercasedASCII: Character {
        guard ("A"..."Z").contains(self), let v = asciiValue else { return self }
        return Character(Unicode.Scalar(v + 32))
    }
}
