import SwiftUI
import UniformTypeIdentifiers
import PodcastCore

struct AddPodcastView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @AppStorage(SettingsKey.podcastIndexKey) private var indexKey = ""
    @AppStorage(SettingsKey.podcastIndexBase) private var indexBase = ""
    @State private var feedText = ""
    @State private var preview: ParsedFeed?
    @State private var busy = false
    @State private var error: String?
    @State private var importing = false
    @State private var searchText = ""
    @State private var results: [PodcastIndexClient.SearchResult] = []
    @State private var subscribed = Set<String>()

    var body: some View {
        Form {
            Section {
                TextField("RSS feed URL", text: $feedText, prompt: Text(verbatim: "https://example.org/feed.xml"))
                    .labelsHidden()
                    .accessibilityLabel("RSS feed URL") // labelsHidden also drops it for VoiceOver on iOS
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit { Task { await fetchPreview() } }
                HStack {
                    #if os(iOS)
                    PasteButton(payloadType: String.self) { strings in feedText = strings.first ?? feedText }
                    #endif
                    Spacer()
                    Button("Fetch feed") { Task { await fetchPreview() } }
                        .buttonStyle(.glassProminent)
                        .disabled(feedText.isEmpty || busy)
                }
            } header: { Text("RSS feed URL") } footer: {
                Text("The feed is fetched straight from the publisher. Nobody else learns what you follow.")
            }

            if busy { Section { ProgressView() } }
            if let error { Section { Text(error).foregroundStyle(.red) } }

            if let preview {
                Section("Preview") {
                    HStack(spacing: 12) {
                        ArtworkView(url: preview.imageURL, title: preview.title, size: 56)
                        VStack(alignment: .leading) {
                            Text(preview.title).font(.headline)
                            Text(([preview.categories.first].compactMap { $0 } + ["\(preview.episodes.count) episodes"]).joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("Supports: " + features(preview)).font(.caption).foregroundStyle(.secondary)
                    Button("Follow") {
                        Task {
                            busy = true; defer { busy = false }
                            do { try await model.subscribe(to: feedText); self.preview = nil; feedText = "" }
                            catch { self.error = "Couldn't follow this feed." }
                        }
                    }
                    .buttonStyle(.glassProminent)
                }
            }

            Section("Other ways in") {
                Button { importing = true } label: { Label("Import OPML file", systemImage: "square.and.arrow.down") }
                if indexKey.isEmpty {
                    Label("Directory search is off. Add your own Podcast Index key in Settings › Directory search.", systemImage: "magnifyingglass")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            if !indexKey.isEmpty {
                Section("Search the Podcast Index") {
                    TextField("Search", text: $searchText, prompt: Text("Search"))
                        .labelsHidden()
                        .accessibilityLabel("Search the Podcast Index")
                        .onSubmit { Task { await search() } }
                    ForEach(results) { r in
                        HStack(spacing: 12) {
                            ArtworkView(url: r.image.flatMap(URL.init(string:)), title: r.title, size: 44)
                            VStack(alignment: .leading) {
                                Text(r.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(r.author ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button(subscribed.contains(r.url.absoluteString) ? "Following" : "Follow") {
                                Task { if (try? await model.subscribe(to: r.url.absoluteString)) != nil { subscribed.insert(r.url.absoluteString) } }
                            }
                            .buttonStyle(.glass)
                            .disabled(subscribed.contains(r.url.absoluteString))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped) // macOS defaults to .columns, which put the placeholder outside the field
        .scrollContentBackground(.hidden)
        .background(SkinBackground().ignoresSafeArea())
        .navigationTitle("Add a podcast")
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "opml") ?? .xml, .xml]) { result in
            guard case let .success(url) = result else { return }
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { error = "Couldn't read that file."; return }
                busy = true; defer { busy = false }
                let r = await model.importOPML(data)
                model.lastMessage = r.message
            }
        }
    }

    private func fetchPreview() async {
        error = nil; preview = nil; busy = true
        defer { busy = false }
        do { preview = try await model.preview(feedText) }
        catch { self.error = "That doesn't look like a podcast feed. Check the link and try again." }
    }

    private func search() async {
        guard let secret = Keychain.read("podcastindex.secret") else { error = "Add your Podcast Index secret in Settings."; return }
        let base = URL(string: indexBase) ?? URL(string: "https://api.podcastindex.org/api/1.0")!
        let client = PodcastIndexClient(credentials: .init(apiKey: indexKey, apiSecret: secret, baseURL: base), http: model.http)
        busy = true; defer { busy = false }
        results = (try? await client.search(searchText)) ?? []
        if results.isEmpty { error = "No results." } else { error = nil }
    }

    private func features(_ f: ParsedFeed) -> String {
        var s: [String] = []
        if f.episodes.contains(where: { $0.chaptersURL != nil }) { s.append("chapters") }
        if f.episodes.contains(where: { !$0.transcripts.isEmpty }) { s.append("transcripts") }
        if f.episodes.contains(where: { !$0.soundbites.isEmpty }) { s.append("soundbites") }
        if !f.persons.isEmpty || f.episodes.contains(where: { !$0.persons.isEmpty }) { s.append("people") }
        if f.value != nil { s.append("value") }
        if !f.funding.isEmpty { s.append("funding") }
        return s.isEmpty ? "standard RSS" : s.joined(separator: ", ")
    }
}
