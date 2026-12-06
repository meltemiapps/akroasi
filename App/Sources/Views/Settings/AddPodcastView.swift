import SwiftUI
import UniformTypeIdentifiers
import PodcastCore

/// Add a show from its link, for podcasts that aren't in any directory. Search is the main way in.
struct AddPodcastView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var feedText = ""
    @State private var preview: ParsedFeed?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                TextField("Podcast link", text: $feedText, prompt: Text(verbatim: "https://example.org/podcast.xml"))
                    .labelsHidden()
                    .accessibilityLabel("Podcast link") // labelsHidden also drops it for VoiceOver on iOS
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
                    Button("Look up") { Task { await fetchPreview() } }
                        .prominentButton()
                        .disabled(feedText.isEmpty || busy)
                }
            } header: { Text("Podcast link") } footer: {
                Text("Paste the link a show publishes for podcast apps. It is fetched straight from the publisher; nobody else learns what you follow.")
            }

            if busy { Section { ProgressView() } }
            if let error { Section { Text(error).foregroundStyle(.red) } }

            if let preview {
                Section("Preview") {
                    HStack(spacing: 12) {
                        ArtworkView(url: preview.imageURL, title: preview.title, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preview.title).font(.headline)
                            Text(([preview.categories.first].compactMap { $0 } + [String(localized: "\(preview.episodes.count) episodes", comment: "Episode count of a show; plural by count")]).joined(separator: " · "))
                                .font(.caption).foregroundStyle(theme.secondaryText)
                            FeatureBadges(feed: preview)
                        }
                    }
                    Button("Follow") {
                        Task {
                            busy = true; defer { busy = false }
                            do { try await model.subscribe(to: feedText); self.preview = nil; feedText = ""; model.lastMessage = String(localized: "Added to your library.") }
                            catch { self.error = String(localized: "Couldn't follow this podcast.") }
                        }
                    }
                    .prominentButton()
                }
            }
        }
        .formStyle(.grouped) // macOS defaults to .columns, which put the placeholder outside the field
        .skinBackdrop()
        .navigationTitle("Add with a link")
    }

    private func fetchPreview() async {
        error = nil; preview = nil; busy = true
        defer { busy = false }
        do { preview = try await model.preview(feedText) }
        catch { self.error = String(localized: "That link doesn't lead to a podcast. Check it and try again.") }
    }
}

/// Bring the shows you follow in another app: most apps can export them as one file.
struct ImportListView: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Text("In your other podcast app, look for Export or Share subscriptions. Save the file, then choose it here.")
                    .font(.callout)
                Button { importing = true } label: { Label("Choose file", systemImage: "doc") }
                    .prominentButton()
                if busy { ProgressView("Adding your shows…") }
            } footer: {
                Text("The file is read on this device. Each show is then fetched from its publisher.")
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Import from another app")
        .fileImporter(isPresented: $importing, allowedContentTypes: [OPMLDocument.type, .xml]) { result in
            guard case let .success(url) = result else { return }
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { model.lastMessage = String(localized: "Couldn't read that file."); return }
                busy = true; defer { busy = false }
                model.lastMessage = await model.importOPML(data).message
            }
        }
    }
}
