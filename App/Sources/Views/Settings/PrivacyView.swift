import SwiftUI
import PodcastCore

struct PrivacyView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKey.iCloudSync) private var iCloud = false
    @AppStorage(SettingsKey.gpodderEnabled) private var gpodder = false
    @AppStorage(SettingsKey.podcastIndexKey) private var indexKey = ""
    @AppStorage(SettingsKey.userAgentMode) private var uaMode = PrivacyHTTPClient.UserAgent.generic.rawValue
    @AppStorage(SettingsKey.customUserAgent) private var customUA = ""

    private struct Request: Identifiable {
        let id = UUID()
        let name: String
        let detail: String
        let on: Bool
    }

    var body: some View {
        Form {
            Section {
                Text("No analytics, no accounts, no crash reporters, no ad networks and no servers of ours. Listening history, positions, subscriptions, Up Next, clips and stations stay on this device unless you turn on sync.")
                    .font(.callout)
            }
            Section("Every network request this app makes") {
                ForEach(requests) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(r.name).font(.body.weight(.semibold))
                            Spacer()
                            Text(r.on ? "On" : "Off").font(.caption.weight(.semibold)).foregroundStyle(r.on ? .green : .secondary)
                        }
                        Text(r.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Section {
                Picker("User-Agent", selection: $uaMode) {
                    ForEach(PrivacyHTTPClient.UserAgent.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                if uaMode == PrivacyHTTPClient.UserAgent.custom.rawValue {
                    TextField("Custom User-Agent", text: $customUA).autocorrectionDisabled()
                }
                Text(model.http.userAgentString).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            } header: { Text("Identity") } footer: {
                Text("Requests carry no cookies, no device identifiers and no account. The User-Agent never includes your device model or app build.")
            }
            Section("Open source") {
                LabeledContent("Licence", value: "MIT")
                Link("Source code", destination: AppInfo.repositoryURL)
                Text("Built only on Apple's frameworks: SwiftUI, SwiftData, AVFoundation, MediaPlayer. No third-party code.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(SkinBackground().ignoresSafeArea())
        .navigationTitle("Open Source & Privacy")
        .onChange(of: uaMode) { model.applyPrivacySettings() }
        .onChange(of: customUA) { model.applyPrivacySettings() }
    }

    private var requests: [Request] {
        [
            Request(name: "RSS feeds", detail: "Direct to each publisher you follow. Conditional requests, no cookies.", on: true),
            Request(name: "Episode audio", detail: "From the publisher or their host, when you stream or download.", on: true),
            Request(name: "Chapters & transcripts", detail: "From the publisher, only when you open an episode.", on: true),
            Request(name: "Artwork", detail: "From the publisher, fetched once and cached on this device.", on: true),
            Request(name: "Directory search", detail: "Podcast Index through your own key or proxy. Adding by RSS link needs nothing.", on: !indexKey.isEmpty),
            Request(name: "iCloud sync", detail: "Your private CloudKit database, under your Apple Account.", on: iCloud),
            Request(name: "Self-hosted sync", detail: "Only to the gPodder-compatible server you enter.", on: gpodder),
            Request(name: "Value 4 Value", detail: "None from this app. Boosts open your own wallet app.", on: false)
        ]
    }
}

struct LegalDocumentView: View {
    let title: String
    let resource: String

    var body: some View {
        ScrollView {
            Text(content)
                .frame(maxWidth: 720, alignment: .leading)
                .padding(20)
                .textSelection(.enabled)
        }
        .scrollContentBackground(.hidden)
        .background(SkinBackground().ignoresSafeArea())
        .navigationTitle(title)
    }

    private var content: AttributedString {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "md"),
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return AttributedString("Not available.") }
        return (try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(raw)
    }
}
