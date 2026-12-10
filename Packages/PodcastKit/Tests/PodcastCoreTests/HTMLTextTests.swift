import Testing
@testable import PodcastCore

@Suite("Show notes as plain text")
struct HTMLTextTests {
    @Test func stripsTagsAndKeepsLinkText() {
        let html = #"<p>Listen to <a href="https://example.org/a?b=1&amp;c=2" title="x > y">our <b>last</b> episode</a>.</p>"#
        #expect(HTMLText.plainText(html) == "Listen to our last episode.")
    }

    @Test func decodesNamedAndNumericEntities() {
        #expect(HTMLText.plainText("<p>Caf&eacute; &amp; t&#233;a &#x2014; &ldquo;hi&rdquo;&nbsp;there</p>")
                == "Café & téa — “hi” there")
        // One pass: an escaped entity stays text, and escaped tags are not treated as tags.
        #expect(HTMLText.plainText("<p>&amp;lt; and &lt;b&gt;</p>") == "&lt; and <b>")
    }

    @Test func breaksAndParagraphs() {
        let html = "<p>First   paragraph\n with  spaces.</p><p>Second<br>line two<br/>line three</p>"
        #expect(HTMLText.plainText(html) == "First paragraph with spaces.\n\nSecond\nline two\nline three")
    }

    @Test func listItemsBecomeBullets() {
        let html = "<p>Links:</p><ul>\n  <li>One</li>\n  <li><a href=\"x\">Two</a></li>\n</ul><p>After</p>"
        #expect(HTMLText.plainText(html) == "Links:\n\n• One\n• Two\n\nAfter")
    }

    @Test func dropsCommentsScriptsAndStyles() {
        let html = "<!-- note --><style>p { color: red }</style><p>Visible</p><SCRIPT>alert('<p>')</SCRIPT><div>Also</div>"
        #expect(HTMLText.plainText(html) == "Visible\n\nAlso")
    }

    @Test func plainTextKeepsItsLineBreaks() {
        let notes = "Line one\nLine two\n\n\n\nNew paragraph  with   spaces\n"
        #expect(HTMLText.plainText(notes) == "Line one\nLine two\n\nNew paragraph with spaces")
    }

    @Test func lessThanThatIsNotATag() {
        #expect(HTMLText.plainText("<p>3 < 5 and 5 > 3</p>") == "3 < 5 and 5 > 3")
        #expect(HTMLText.plainText("a <3 b") == "a <3 b")
    }

    @Test func emptyAndWhitespaceOnly() {
        #expect(HTMLText.plainText("") == "")
        #expect(HTMLText.plainText("  <p> </p>\n<br> ") == "")
    }

    @Test func unclosedTagsDoNotLoseText() {
        #expect(HTMLText.plainText("<p>Start <b>bold") == "Start bold")
        #expect(HTMLText.plainText("End <a href=\"x\"") == "End")
    }
}
