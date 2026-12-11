import Foundation

/// Loose matching of a spoken or typed name against show and station titles, in any script: case, accents and
/// Greek tonos are ignored ("ακροαση" finds "Ακρόαση"), as are punctuation and spacing differences.
public enum TitleMatch {
    /// Folded form used for comparison.
    public static func fold(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ς", with: "σ") // final sigma
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
            .map(Character.init))
            .split(separator: " ").joined(separator: " ")
    }

    /// Whether `query` names `title`: every word of the query appears in the title.
    public static func matches(_ query: String, title: String) -> Bool {
        let q = fold(query).split(separator: " ")
        guard !q.isEmpty else { return false }
        let t = fold(title)
        return q.allSatisfy { t.contains($0) }
    }

    /// Titles ranked for a query: exact, then prefix, then the rest that match, each group in its original order.
    public static func ranked<T>(_ items: [T], query: String, title: (T) -> String) -> [T] {
        let q = fold(query)
        let hits = items.filter { matches(query, title: title($0)) }
        func rank(_ t: String) -> Int { let f = fold(t); return f == q ? 0 : f.hasPrefix(q) ? 1 : 2 }
        return hits.enumerated().sorted { (rank(title($0.element)), $0.offset) < (rank(title($1.element)), $1.offset) }.map(\.element)
    }
}
