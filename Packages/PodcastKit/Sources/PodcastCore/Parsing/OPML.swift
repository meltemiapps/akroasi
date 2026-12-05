import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct OPMLOutline: Sendable, Equatable, Hashable {
    public var title: String
    public var feedURL: URL
    public var htmlURL: URL?
    public init(title: String, feedURL: URL, htmlURL: URL? = nil) {
        self.title = title; self.feedURL = feedURL; self.htmlURL = htmlURL
    }
}

public enum OPML {
    /// Reads every outline with an `xmlUrl`, at any depth. Duplicates are removed.
    public static func parse(data: Data) throws -> [OPMLOutline] {
        final class Delegate: NSObject, XMLParserDelegate {
            var outlines: [OPMLOutline] = []
            var seen = Set<String>()
            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                        qualifiedName qName: String?, attributes a: [String: String] = [:]) {
                guard elementName.lowercased() == "outline" else { return }
                let lower = Dictionary(uniqueKeysWithValues: a.map { ($0.key.lowercased(), $0.value) })
                guard let raw = lower["xmlurl"]?.trimmingCharacters(in: .whitespaces),
                      let url = URL(string: raw), url.scheme != nil else { return }
                let key = url.absoluteString.lowercased()
                guard seen.insert(key).inserted else { return }
                let title = lower["title"] ?? lower["text"] ?? url.host ?? raw
                outlines.append(OPMLOutline(title: title, feedURL: url, htmlURL: lower["htmlurl"].flatMap(URL.init(string:))))
            }
        }
        let d = Delegate()
        let p = XMLParser(data: data)
        p.shouldResolveExternalEntities = false
        p.delegate = d
        if !p.parse(), d.outlines.isEmpty {
            throw FeedParserError.malformed(p.parserError?.localizedDescription ?? "Invalid OPML")
        }
        return d.outlines
    }

    /// Writes an OPML 2.0 document.
    public static func export(_ outlines: [OPMLOutline], title: String = "Akroasi subscriptions", date: Date = Date()) -> Data {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head>
            <title>\(escape(title))</title>
            <dateCreated>\(f.string(from: date))</dateCreated>
          </head>
          <body>

        """
        for o in outlines {
            var line = "    <outline type=\"rss\" text=\"\(escape(o.title))\" title=\"\(escape(o.title))\" xmlUrl=\"\(escape(o.feedURL.absoluteString))\""
            if let h = o.htmlURL { line += " htmlUrl=\"\(escape(h.absoluteString))\"" }
            xml += line + "/>\n"
        }
        xml += "  </body>\n</opml>\n"
        return Data(xml.utf8)
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
