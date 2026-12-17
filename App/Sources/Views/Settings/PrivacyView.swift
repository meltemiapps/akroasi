import SwiftUI
import PodcastCore

struct PrivacyView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKey.iCloudSync) private var iCloud = false
    @AppStorage(SettingsKey.gpodderEnabled) private var gpodder = false
    @AppStorage(SettingsKey.appleDirectory) private var appleDirectory = true
    @AppStorage(SettingsKey.userAgentMode) private var uaMode = PrivacyHTTPClient.UserAgent.generic.rawValue
    @AppStorage(SettingsKey.customUserAgent) private var customUA = ""

    private struct Request: Identifiable {
        let id = UUID()
        let name: LocalizedStringKey
        let detail: LocalizedStringKey
        let on: Bool
    }

    var body: some View {
        Form {
            Section {
                Text("No analytics, no tracking and no data collection of any kind: no accounts, no crash reporters, no ad networks and no servers of ours. Listening history, positions, subscriptions, Up Next, clips, stations and boosts stay on this device unless you turn on sync. App Store privacy label: Data Not Collected.")
                    .font(.callout)
            }
            Section("Every network request this app makes") {
                ForEach(requests) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(r.name).font(.body.weight(.semibold))
                            Spacer()
                            (r.on ? Text("On") : Text("Off")).font(.caption.weight(.semibold)).foregroundStyle(r.on ? .green : .secondary)
                        }
                        Text(r.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            #if os(iOS)
            Section {
                ForEach(local) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.name).font(.body.weight(.semibold))
                        Text(r.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: { Text("Between your own devices") } footer: {
                Text("Neither of these uses the internet.")
            }
            #endif
            Section {
                Picker("User-Agent", selection: $uaMode) {
                    ForEach(PrivacyHTTPClient.UserAgent.allCases, id: \.rawValue) { Text($0.localizedLabel).tag($0.rawValue) }
                }
                if uaMode == PrivacyHTTPClient.UserAgent.custom.rawValue {
                    TextField("Custom User-Agent", text: $customUA).autocorrectionDisabled()
                }
                Text(model.http.userAgentString).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            } header: { Text("Identity") } footer: {
                Text("Requests carry no cookies, no device identifiers and no account. The User-Agent never includes your device model or app build.")
            }
            Section("Open source") {
                LabeledContent("Licence", value: "GPLv3")
                Link("Source code", destination: AppInfo.repositoryURL)
                Text("Built only on Apple's frameworks: SwiftUI, SwiftData, AVFoundation, MediaPlayer. No third-party code.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Open Source & Privacy")
        .onChange(of: uaMode) { model.applyPrivacySettings() }
        .onChange(of: customUA) { model.applyPrivacySettings() }
    }

    /// Not network requests: what the widgets and the Watch get, and how.
    private var local: [Request] {
        [
            Request(name: "Widgets (App Group)", detail: "A small summary for the widgets and the Watch (what's playing, Up Next, favourites, stations) and artwork thumbnails, kept in a folder on this iPhone or iPad that only Akroasi and its widgets can read.", on: true),
            Request(name: "Apple Watch", detail: "That summary goes to your paired Apple Watch, and the Watch's commands come back, directly between the two devices through their pairing. No server is involved.", on: true)
        ]
    }

    private var requests: [Request] {
        var list = [
            Request(name: "RSS feeds", detail: "Direct to each publisher you follow. Conditional requests, no cookies.", on: true),
            Request(name: "Episode audio", detail: "From the publisher or their host, when you stream or download.", on: true),
            Request(name: "Chapters & transcripts", detail: "From the publisher, only when you open an episode.", on: true),
            Request(name: "Artwork", detail: "From the publisher, fetched once and cached on this device.", on: true),
            Request(name: "Podcast search — Apple's podcast directory", detail: "On by default. Sent only what you type and the store regions searched (and your region, for popular shows). No account, identifier or history.", on: appleDirectory),
            Request(name: "Podcast search — Podcast Index", detail: "The open Podcasting 2.0 directory, on by default. Sent only what you type, and whether the Value filter is on. No account, identifier or history.", on: model.podcastIndexCredentials != nil),
            Request(name: "iCloud sync", detail: "Your private CloudKit database, under your Apple Account.", on: iCloud),
            Request(name: "iCloud key-value sync", detail: "Your subscriptions, queue and resume points, stored in your private iCloud; nothing goes to us. Off when iCloud is off.", on: model.manifests.isMirroring),
            Request(name: "Self-hosted sync", detail: "Only to the gPodder-compatible server you enter.", on: gpodder),
            Request(name: "Value 4 Value", detail: "None from this app. Boosts open your own wallet app; the boost history stays on this device.", on: false)
        ]
        #if os(iOS) || os(macOS)
        // Captions are made on iPhone, iPad and Mac only.
        list.insert(Request(name: "Speech model for captions", detail: "Downloaded from Apple by the system the first time you make captions in a language. The audio is analysed on this device and never sent anywhere.", on: true), at: list.count - 2)
        #endif
        return list
    }
}

struct LegalDocumentView: View {
    let title: LocalizedStringKey
    let resource: String

    var body: some View {
        ScrollView {
            Text(content)
                .frame(maxWidth: 720, alignment: .leading)
                .padding(20)
                .textSelection(.enabled)
        }
        .skinBackdrop()
        .navigationTitle(title)
    }

    private var content: AttributedString {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "md"),
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return AttributedString(String(localized: "Not available.")) }
        // Inline Markdown keeps the line breaks; headings ("# …") become bold lines instead of showing their marks.
        let text = raw.components(separatedBy: "\n").map { line -> String in
            guard line.hasPrefix("#") else { return line }
            return "**" + line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces) + "**"
        }.joined(separator: "\n")
        return (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(raw)
    }
}

extension PrivacyHTTPClient.UserAgent {
    /// The setting's name in the listener's language.
    var localizedLabel: String {
        switch self {
        case .generic: String(localized: "Generic", comment: "User-Agent choice: a plain app name")
        case .browser: String(localized: "Browser-like", comment: "User-Agent choice: looks like a web browser")
        case .custom: String(localized: "Custom", comment: "User-Agent choice: typed by the listener")
        }
    }
}
