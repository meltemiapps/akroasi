import Foundation
import Testing

/// Every String Catalog in the repository (the app's, its Info.plist's and each PodcastKit module's) must be
/// fully translated into all six languages. Fails on a missing key, an untranslated or "needs review" entry,
/// an empty value, an incomplete plural, or a key no longer in the code (stale).
@Suite struct LocalizationTests {
    /// The languages besides the English base. es-419 carries the Mexican text for the rest of Latin America.
    static let languages = ["el", "es", "es-MX", "es-419", "it", "fr"]

    static var repoRoot: URL {
        // …/Packages/PodcastKit/Tests/PodcastCoreTests/LocalizationTests.swift → the repository root.
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        return url
    }

    static var catalogs: [URL] {
        let root = repoRoot
        return ["App/Resources/Localizable.xcstrings", "App/Resources/InfoPlist.xcstrings", "App/Resources/AppShortcuts.xcstrings",
                "Widgets/Localizable.xcstrings", "Watch/Localizable.xcstrings", "WatchWidgets/Localizable.xcstrings",
                "Packages/PodcastKit/Sources/PodcastStore/Resources/Localizable.xcstrings",
                "Packages/PodcastKit/Sources/PodcastPlayback/Resources/Localizable.xcstrings"]
            .map { root.appendingPathComponent($0) }
    }

    @Test func catalogsExist() {
        for url in Self.catalogs {
            #expect(FileManager.default.fileExists(atPath: url.path), "missing catalog \(url.path)")
        }
    }

    @Test(arguments: catalogs)
    func everyKeyIsTranslated(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: Any])
        #expect(!strings.isEmpty, "\(url.lastPathComponent) has no strings")
        var problems: [String] = []
        for (key, value) in strings {
            guard let entry = value as? [String: Any] else { problems.append("bad entry \(key)"); continue }
            if entry["shouldTranslate"] as? Bool == false { continue }
            if entry["extractionState"] as? String == "stale" { problems.append("stale (no longer in the code): \(key)") }
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            for language in Self.languages {
                guard let loc = localizations[language] as? [String: Any] else {
                    problems.append("\(language) missing: \(key)"); continue
                }
                problems += Self.check(loc, path: "\(language) \(key)")
            }
        }
        let report = problems.sorted().prefix(40).joined(separator: "\n")
        #expect(problems.isEmpty, "\(url.lastPathComponent): \(problems.count) problems\n\(report)")
    }

    /// A localisation is either a translated string unit or plural variations whose every form is translated;
    /// plurals need at least "one" and "other".
    static func check(_ loc: [String: Any], path: String) -> [String] {
        if let unit = loc["stringUnit"] as? [String: Any] {
            let state = unit["state"] as? String
            let value = unit["value"] as? String ?? ""
            if state != "translated" { return ["\(path): state \(state ?? "none")"] }
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return ["\(path): empty"] }
            return []
        }
        if let set = loc["stringSet"] as? [String: Any] { // Siri phrases: one or more per language
            let values = set["values"] as? [String] ?? []
            if set["state"] as? String != "translated" { return ["\(path): state \(set["state"] as? String ?? "none")"] }
            if values.isEmpty || values.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) { return ["\(path): empty phrase"] }
            return []
        }
        if let variations = loc["variations"] as? [String: Any], let plural = variations["plural"] as? [String: Any] {
            var problems: [String] = []
            for category in ["one", "other"] where plural[category] == nil { problems.append("\(path): plural lacks \(category)") }
            for (category, form) in plural {
                guard let form = form as? [String: Any] else { problems.append("\(path) [\(category)]: bad"); continue }
                problems += check(form, path: "\(path) [\(category)]")
            }
            return problems
        }
        return ["\(path): no value"]
    }
}
