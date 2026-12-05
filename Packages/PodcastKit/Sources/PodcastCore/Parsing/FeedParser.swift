import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public enum FeedParserError: Error, Equatable {
    case malformed(String)
    case notAFeed
}

/// Streaming parser for RSS 2.0 and Atom, including the iTunes tags and the
/// Podcasting 2.0 `podcast:` namespace (https://podcastindex.org/namespace/1.0).
public final class FeedParser: NSObject, XMLParserDelegate {
    public static func parse(data: Data) throws -> ParsedFeed {
        let delegate = FeedParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        let ok = parser.parse()
        if !ok, !delegate.sawRoot {
            throw FeedParserError.malformed(parser.parserError?.localizedDescription ?? "unknown")
        }
        guard delegate.sawRoot else { throw FeedParserError.notAFeed }
        delegate.finish()
        return delegate.feed
    }

    // MARK: State

    private enum NS { case rss, itunes, podcast, atom, content, other }

    private var feed = ParsedFeed()
    private var episode: ParsedEpisode?
    private var stack: [(name: String, ns: NS, attributes: [String: String])] = []
    private var text = ""
    private var sawRoot = false
    private var isAtom = false
    private var inChannelImage = false
    private var value: ValueBlock?
    private var alternate: AlternateEnclosure?
    private var categoryDepth = 0

    private func ns(_ uri: String?) -> NS {
        guard let uri = uri?.lowercased(), !uri.isEmpty else { return .rss }
        if uri.contains("itunes.com/dtds/podcast") { return .itunes }
        // Tolerate the common incorrect namespace URIs still seen in the wild.
        if uri.contains("podcastindex.org/namespace") || uri.contains("podcast-namespace") { return .podcast }
        if uri.contains("www.w3.org/2005/atom") { return .atom }
        if uri.contains("purl.org/rss/1.0/modules/content") { return .content }
        return .other
    }

    private func url(_ s: String?) -> URL? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return URL(string: s) ?? URL(string: s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "")
    }

    private func bool(_ s: String?) -> Bool {
        guard let s = s?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return s == "yes" || s == "true" || s == "explicit"
    }

    // MARK: XMLParserDelegate

    public func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                       qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        let space = ns(namespaceURI)
        let name = elementName
        if !sawRoot {
            sawRoot = (name == "rss" || name == "feed" || name == "RDF")
            isAtom = (name == "feed" && space == .atom)
        }
        stack.append((name, space, a))
        text = ""

        switch (space, name) {
        case (.rss, "item"), (.atom, "entry"):
            episode = ParsedEpisode()
        case (.rss, "image") where episode == nil:
            inChannelImage = true
        case (.rss, "enclosure"):
            if let u = url(a["url"]) {
                episode?.enclosure = Enclosure(url: u, length: a["length"].flatMap { Int64($0) }, mimeType: a["type"])
            }
        case (.atom, "link"):
            handleAtomLink(a)
        case (.itunes, "image"):
            if let u = url(a["href"]) {
                if episode != nil { episode?.imageURL = u } else { feed.imageURL = u } // prefer iTunes artwork
            }
        case (.itunes, "category"):
            categoryDepth += 1
            if episode == nil, categoryDepth == 1, let t = a["text"]?.trimmingCharacters(in: .whitespaces), !t.isEmpty, !feed.categories.contains(t) {
                feed.categories.append(t)
            }
        case (.podcast, "liveItem"):
            feed.hasLiveItem = true
        case (.podcast, "chapters"):
            episode?.chaptersURL = url(a["url"])
            episode?.chaptersType = a["type"]
        case (.podcast, "transcript"):
            if let u = url(a["url"]), let type = a["type"] {
                episode?.transcripts.append(TranscriptLink(url: u, mimeType: type, language: a["language"], rel: a["rel"]))
            }
        case (.podcast, "soundbite"):
            if let start = a["startTime"].flatMap(Double.init), let dur = a["duration"].flatMap(Double.init) {
                episode?.soundbites.append(Soundbite(start: start, duration: dur))
            }
        case (.podcast, "value"):
            value = ValueBlock(type: a["type"] ?? "lightning", method: a["method"] ?? "keysend", suggested: a["suggested"])
        case (.podcast, "valueRecipient"):
            let r = ValueRecipient(
                name: a["name"] ?? "Recipient",
                type: a["type"] ?? "node",
                address: a["address"] ?? "",
                split: a["split"].flatMap(Double.init) ?? 0,
                customKey: a["customKey"], customValue: a["customValue"],
                isFee: bool(a["fee"])
            )
            value?.recipients.append(r)
        case (.podcast, "alternateEnclosure"):
            var alt = AlternateEnclosure()
            alt.mimeType = a["type"]
            alt.length = a["length"].flatMap { Int64($0) }
            alt.bitrate = a["bitrate"].flatMap(Double.init)
            alt.height = a["height"].flatMap(Int.init)
            alt.language = a["lang"]
            alt.title = a["title"]
            alt.isDefault = bool(a["default"])
            alternate = alt
        case (.podcast, "source"):
            if let u = url(a["uri"]) { alternate?.sources.append(u) }
        default:
            break
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    public func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let space = ns(namespaceURI)
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = stack.last?.attributes ?? [:]
        defer {
            if !stack.isEmpty { stack.removeLast() }
            text = ""
        }
        let parent = stack.count >= 2 ? stack[stack.count - 2].name : ""

        if episode != nil {
            endEpisodeElement(space: space, name: elementName, value: value, attributes: a, parent: parent)
        } else {
            endChannelElement(space: space, name: elementName, value: value, attributes: a, parent: parent)
        }
    }

    private func endEpisodeElement(space: NS, name: String, value v: String, attributes a: [String: String], parent: String) {
        switch (space, name) {
        case (.rss, "item"), (.atom, "entry"):
            if var ep = episode {
                if ep.guid.isEmpty { ep.guid = ep.enclosure?.url.absoluteString ?? ep.link?.absoluteString ?? ep.title }
                feed.episodes.append(ep)
            }
            episode = nil
        case (.rss, "title"), (.atom, "title"):
            if episode?.title.isEmpty ?? false { episode?.title = v }
        case (.itunes, "title"):
            if !v.isEmpty { episode?.title = v }
        case (.rss, "guid"), (.atom, "id"):
            episode?.guid = v
        case (.rss, "link"):
            episode?.link = url(v)
        case (.rss, "pubDate"), (.atom, "published"):
            episode?.publishedAt = TimeParsing.date(v)
        case (.atom, "updated"):
            if episode?.publishedAt == nil { episode?.publishedAt = TimeParsing.date(v) }
        case (.rss, "description"), (.atom, "summary"):
            if episode?.summary.isEmpty ?? true { episode?.summary = v }
        case (.content, "encoded"), (.atom, "content"):
            if !v.isEmpty { episode?.summary = v }
        case (.itunes, "summary"):
            if episode?.summary.isEmpty ?? true { episode?.summary = v }
        case (.itunes, "duration"):
            episode?.duration = TimeParsing.duration(v)
        case (.itunes, "season"), (.podcast, "season"):
            episode?.season = Int(v)
        case (.itunes, "episode"), (.podcast, "episode"):
            if let n = Int(v) ?? Double(v).map({ Int($0) }) { episode?.episodeNumber = n }
        case (.itunes, "explicit"):
            episode?.isExplicit = bool(v)
        case (.podcast, "soundbite"):
            if !v.isEmpty, var last = episode?.soundbites.popLast() {
                last.title = v
                episode?.soundbites.append(last)
            }
        case (.podcast, "person"):
            if let p = person(v, a) { episode?.persons.append(p) }
        case (.podcast, "location"):
            if !v.isEmpty { episode?.location = PodcastLocation(name: v, geo: a["geo"], osm: a["osm"]) }
        case (.podcast, "funding"):
            if let u = url(a["url"]) { episode?.funding.append(FundingLink(url: u, title: v.isEmpty ? "Support" : v)) }
        case (.podcast, "value"):
            episode?.value = self.value
            self.value = nil
        case (.podcast, "alternateEnclosure"):
            if let alt = alternate { episode?.alternateEnclosures.append(alt) }
            alternate = nil
        default:
            break
        }
    }

    private func endChannelElement(space: NS, name: String, value v: String, attributes a: [String: String], parent: String) {
        switch (space, name) {
        case (.rss, "title") where parent == "channel", (.atom, "title") where parent == "feed":
            feed.title = v
        case (.rss, "link") where parent == "channel":
            feed.link = url(v)
        case (.rss, "description") where parent == "channel", (.atom, "subtitle"):
            if feed.summary.isEmpty { feed.summary = v }
        case (.itunes, "summary"):
            if feed.summary.isEmpty { feed.summary = v }
        case (.itunes, "author"):
            if feed.author.isEmpty { feed.author = v }
        case (.atom, "name") where parent == "author":
            if feed.author.isEmpty { feed.author = v }
        case (.rss, "language"):
            feed.language = v
        case (.rss, "url") where inChannelImage:
            if feed.imageURL == nil { feed.imageURL = url(v) }
        case (.rss, "image"):
            inChannelImage = false
        case (.atom, "logo"), (.atom, "icon"):
            if feed.imageURL == nil { feed.imageURL = url(v) }
        case (.itunes, "category"):
            categoryDepth -= 1
        case (.itunes, "explicit"):
            feed.isExplicit = bool(v)
        case (.podcast, "guid"):
            feed.podcastGUID = v
        case (.podcast, "locked"):
            feed.locked = LockedInfo(isLocked: bool(v), owner: a["owner"])
        case (.podcast, "funding"):
            if let u = url(a["url"]) { feed.funding.append(FundingLink(url: u, title: v.isEmpty ? "Support" : v)) }
        case (.podcast, "person"):
            if let p = person(v, a) { feed.persons.append(p) }
        case (.podcast, "location"):
            if !v.isEmpty { feed.location = PodcastLocation(name: v, geo: a["geo"], osm: a["osm"]) }
        case (.podcast, "value"):
            feed.value = self.value
            self.value = nil
        default:
            break
        }
    }

    private func person(_ name: String, _ a: [String: String]) -> PodcastPerson? {
        guard !name.isEmpty else { return nil }
        return PodcastPerson(name: name, role: (a["role"] ?? "host").lowercased(), group: (a["group"] ?? "cast").lowercased(),
                             imageURL: url(a["img"]), href: url(a["href"]))
    }

    private func handleAtomLink(_ a: [String: String]) {
        guard let href = url(a["href"]) else { return }
        let rel = a["rel"] ?? "alternate"
        if episode != nil {
            switch rel {
            case "enclosure":
                episode?.enclosure = Enclosure(url: href, length: a["length"].flatMap { Int64($0) }, mimeType: a["type"])
            case "alternate":
                if episode?.link == nil { episode?.link = href }
            default: break
            }
        } else if rel == "alternate", feed.link == nil {
            feed.link = href
        }
    }

    private func finish() {
        // Newest first, keeping feed order for undated items.
        feed.episodes = feed.episodes.enumerated().sorted { l, r in
            switch (l.element.publishedAt, r.element.publishedAt) {
            case let (a?, b?): return a > b
            default: return l.offset < r.offset
            }
        }.map(\.element)
    }
}
