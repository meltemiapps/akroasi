import SwiftUI
import UniformTypeIdentifiers
import PodcastCore
import PodcastPlayback

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.skin) private var skinRaw = Skin.aegean.rawValue
    @AppStorage(SettingsKey.iCloudSync) private var iCloud = false
    @AppStorage(SettingsKey.gpodderEnabled) private var gpodder = false
    @AppStorage(SettingsKey.appleDirectory) private var appleDirectory = true
    @AppStorage(SettingsKey.v4vBoostSats) private var boost = 1000

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle").font(.system(size: 44)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        (syncOn ? Text("Sync is on") : Text("Not signed in")).font(.headline)
                        (syncOn ? (iCloud ? Text("Syncing through your iCloud account.") : Text("Syncing with your own server."))
                                : Text("Everything stays on this device. Sign in only if you want sync."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                NavigationLink { SyncSettingsView() } label: { syncOn ? Text("Manage sync") : Text("Turn on sync (optional)") }
            }

            Section {
                Toggle(isOn: $appleDirectory) { SettingsLabel("Search Apple's podcast directory", icon: "magnifyingglass", color: Color(hex: 0x0B7285)) }
            } header: { Text("Search") } footer: {
                Text("Only the words you type are sent, with no account, identifier or history.")
            }

            Section("Support creators") {
                NavigationLink { ValueSettingsView() } label: {
                    LabeledContent { Text("\(boost) sats") } label: { SettingsLabel("Value 4 Value", icon: "bolt", color: Color(hex: 0xF08C00)) }
                }
            }

            Section("Appearance") {
                #if os(macOS)
                // In this grouped form the macOS pop-up drew no value, so the Mac gets a menu that names the current look.
                LabeledContent {
                    Menu {
                        ForEach(Skin.allCases) { s in Button(s.label) { skinRaw = s.rawValue } }
                    } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: Skin(stored: skinRaw).label)
                            Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                } label: { SettingsLabel("Look", icon: "paintpalette", color: Color(hex: 0x7048E8)) }
                #else
                Picker(selection: $skinRaw) {
                    ForEach(Skin.allCases) { Text($0.label).tag($0.rawValue) }
                } label: { SettingsLabel("Look", icon: "paintpalette", color: Color(hex: 0x7048E8)) }
                #endif
                LanguageRow()
            }

            Section("Listening") {
                NavigationLink { PlaybackSettingsView() } label: { SettingsLabel("Playback", icon: "play.circle", color: Color(hex: 0x3B5BDB)) }
                    .accessibilityIdentifier("settings-playback")
                NavigationLink { StorageSettingsView() } label: {
                    LabeledContent { Text(ByteCountFormatter.string(fromByteCount: downloads.usedBytes(), countStyle: .file)) } label: { SettingsLabel("Downloads & storage", icon: "arrow.down.circle", color: Color(hex: 0x2B8A3E)) }
                }
                NavigationLink { SyncSettingsView() } label: {
                    LabeledContent { syncOn ? Text("On") : Text("Off") } label: { SettingsLabel("Cloud sync", icon: "icloud", color: Color(hex: 0x1C7ED6)) }
                }
            }

            Section {
                NavigationLink { AdvancedSettingsView() } label: { SettingsLabel("Advanced", icon: "wrench.and.screwdriver", color: Color(hex: 0x495057)) }
            } footer: {
                Text("Optional tools for moving between apps and adding shows by hand.")
            }

            Section("About") {
                NavigationLink { FeaturesView() } label: { SettingsLabel("Features", icon: "sparkles", color: Color(hex: 0x3BA9AD)) }
                    .accessibilityIdentifier("settings-features")
                NavigationLink { PrivacyView() } label: { SettingsLabel("Open Source & Privacy", icon: "hand.raised", color: Color(hex: 0x0CA678)) }
                    .accessibilityIdentifier("settings-privacy")
                NavigationLink { LegalDocumentView(title: "Terms of Service", resource: "TERMS") } label: { SettingsLabel("Terms of Service", icon: "doc.text", color: Color(hex: 0x5C7CFA)) }
                NavigationLink { LegalDocumentView(title: "Privacy Policy", resource: "PRIVACY") } label: { SettingsLabel("Privacy Policy", icon: "lock", color: Color(hex: 0x495057)) }
                    .accessibilityIdentifier("settings-privacy-policy")
                NavigationLink { LegalDocumentView(title: "Licence", resource: "LICENSE") } label: { SettingsLabel("Licence & credits", icon: "chevron.left.forwardslash.chevron.right", color: Color(hex: 0x862E9C)) }
                Link(destination: URL(string: "mailto:\(AppInfo.supportEmail)?subject=Akroasi%20feedback")!) {
                    SettingsLabel("Send feedback", icon: "envelope", color: Color(hex: 0xE8590C))
                }
                LabeledContent("Version", value: AppInfo.version)
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Settings")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Done").accessibilityIdentifier("settings-done")
            }
        }
        #endif
    }

    private var syncOn: Bool { iCloud || gpodder }
}

/// Technical options: links, OPML files and a personal Podcast Index key. Everything here is optional.
struct AdvancedSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKey.podcastIndexKey) private var indexKey = ""
    @State private var exporting = false
    @State private var importing = false

    var body: some View {
        Form {
            Section {
                NavigationLink { AddPodcastView() } label: { SettingsLabel("Add by RSS link", icon: "dot.radiowaves.up.forward", color: Color(hex: 0xE8590C)) }
                Button { importing = true } label: { SettingsLabel("Import OPML", icon: "square.and.arrow.down", color: Color(hex: 0x1098AD)) }
                Button { exporting = true } label: { SettingsLabel("Export OPML", icon: "square.and.arrow.up", color: Color(hex: 0x1098AD)) }
            } header: { Text("Library") } footer: {
                Text("OPML is the subscription list format podcast apps use to move between each other.")
            }
            Section {
                NavigationLink { DirectorySettingsView() } label: {
                    LabeledContent { !indexKey.isEmpty ? Text("Your key") : model.podcastIndexCredentials != nil ? Text("Built in") : Text("Not set") } label: { SettingsLabel("Podcast Index key", icon: "key", color: Color(hex: 0x868E96)) }
                }
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Advanced")
        .fileExporter(isPresented: $exporting, document: OPMLDocument(data: model.store.exportOPML()),
                      contentType: OPMLDocument.type, defaultFilename: String(localized: "Akroasi Subscriptions", comment: "File name for the exported subscription list; .opml is added") + ".opml") { _ in }
        .fileImporter(isPresented: $importing, allowedContentTypes: [OPMLDocument.type, .xml]) { result in
            guard case let .success(url) = result else { return }
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return }
                let r = await model.importOPML(data)
                model.lastMessage = r.message
            }
        }
    }
}

/// A settings row label with a coloured rounded-square icon, as in the mock-up and iOS Settings.
struct SettingsLabel: View {
    let title: LocalizedStringKey
    let icon: String
    let color: Color
    init(_ title: LocalizedStringKey, icon: String, color: Color) { self.title = title; self.icon = icon; self.color = color }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}

enum AppInfo {
    static var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
    static let supportEmail = "support@meltemiapps.co.uk"
    static let repositoryURL = URL(string: "https://github.com/meltemiapps/akroasi")!
}

struct OPMLDocument: FileDocument {
    static let type = UTType(importedAs: "org.opml.opml", conformingTo: .xml)
    static var readableContentTypes: [UTType] { [type, .xml] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

// MARK: Sync

struct SyncSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKey.iCloudSync) private var iCloud = false
    @AppStorage(SettingsKey.gpodderEnabled) private var gpodder = false
    @AppStorage(SettingsKey.gpodderServer) private var server = ""
    @AppStorage(SettingsKey.gpodderUser) private var user = ""
    @State private var password = ""
    @State private var status: String?
    @State private var restartNeeded = false

    var body: some View {
        Form {
            Section {
                Text("Off by default. Turn one on to keep subscriptions, Up Next and progress in step across your devices. We never see the data.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Toggle("iCloud", isOn: $iCloud)
                    .onChange(of: iCloud) { restartNeeded = true }
            } footer: {
                restartNeeded ? Text("Restart the app to switch storage.") : Text("Uses the Apple Account already on this device, in your private iCloud database. No separate login.")
            }
            Section {
                Toggle("Self-hosted server", isOn: $gpodder)
                if gpodder {
                    TextField("Server address", text: $server, prompt: Text(verbatim: "https://cloud.example.org/index.php/apps/gpoddersync"))
                        #if os(iOS)
                        .keyboardType(.URL).textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    TextField("Username", text: $user)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    SecureField("App password", text: $password)
                    Button("Sign in") { Task { await signIn() } }
                        .prominentButton()
                        .disabled(server.isEmpty || user.isEmpty || password.isEmpty)
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                }
            } footer: {
                Text("gPodder-compatible, such as Nextcloud gPodder Sync. HTTPS only. Your password is stored in the Keychain on this device.")
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Sync (optional)")
    }

    private func signIn() async {
        guard let url = URL(string: server), url.scheme == "https" else { status = String(localized: "Use an https:// address."); return }
        let client = GPodderSyncClient(account: .init(server: url, username: user), password: password)
        do {
            try await client.login()
            Keychain.save(password, for: "gpodder.\(user)")
            password = ""
            status = String(localized: "Signed in. Syncing now.")
            await model.syncWithGPodderIfEnabled()
        } catch {
            status = String(localized: "Couldn't sign in. Check the address, username and app password.")
        }
    }
}

// MARK: Directory

struct DirectorySettingsView: View {
    @AppStorage(SettingsKey.podcastIndexKey) private var key = ""
    @AppStorage(SettingsKey.podcastIndexBase) private var base = ""
    @State private var secret = ""

    var body: some View {
        Form {
            Section {
                TextField("API key", text: $key).autocorrectionDisabled()
                SecureField(Keychain.read("podcastindex.secret") == nil ? String(localized: "API secret") : String(localized: "API secret (saved)"), text: $secret)
                TextField("Proxy URL (optional)", text: $base, prompt: Text(verbatim: "https://api.podcastindex.org/api/1.0")).autocorrectionDisabled()
                Button("Save") {
                    if !secret.isEmpty { Keychain.save(secret, for: "podcastindex.secret"); secret = "" }
                }
                if !key.isEmpty {
                    Button("Remove key", role: .destructive) { key = ""; Keychain.delete("podcastindex.secret") }
                }
            } footer: {
                Text("Optional. Search already works without this. A free key of your own from podcastindex.org, or a proxy you run, replaces the app's built-in access. The secret is kept in the Keychain on this device.")
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Podcast Index key")
    }
}

// MARK: Value 4 Value

struct ValueSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKey.v4vBoostSats) private var boost = 1000
    @AppStorage(SettingsKey.v4vWalletURI) private var walletURI = ""

    var body: some View {
        Form {
            Section {
                Text("Send support straight to creators, split the way their feed asks. Your own wallet app holds the money and makes the payment; this app never does.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Stepper("Default boost: \(boost) sats", value: $boost, in: 100...100_000, step: 100)
            } header: { Text("Amount") }
            Section {
                TextField("Wallet link (optional)", text: $walletURI, prompt: Text(verbatim: "lightning:"))
                    .autocorrectionDisabled()
            } header: { Text("Wallet") } footer: {
                Text("Boosts open in the wallet app that handles lightning: links on this device.")
            }
            Section("Boost history (this device only)") {
                let history = model.boostHistory
                if history.isEmpty {
                    Text("No boosts yet.").foregroundStyle(.secondary)
                }
                ForEach(history) { b in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(b.showTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text("\(b.sats) sats").font(.subheadline.monospacedDigit())
                        }
                        Text([b.episodeTitle, b.message.isEmpty ? nil : String(localized: "“\(b.message)”", comment: "A boost message in quotation marks; use your language's quotation marks")].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        Text(b.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                if !history.isEmpty {
                    Button("Clear history", role: .destructive) { model.boostHistory = [] }
                }
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Value 4 Value")
    }
}

// MARK: Playback and storage

struct PlaybackSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SettingsKey.defaultSpeed) private var speed = 1.0
    @AppStorage(SettingsKey.skipBack) private var back = 15.0
    @AppStorage(SettingsKey.skipForward) private var forward = 30.0
    @AppStorage(SettingsKey.autoPlayNext) private var autoNext = true

    var body: some View {
        Form {
            Picker("Default speed", selection: $speed) {
                ForEach([0.8, 1.0, 1.2, 1.5, 1.75, 2.0], id: \.self) { Text(rateLabel(Float($0))).tag($0) }
            }
            Picker("Skip back", selection: $back) { ForEach([5.0, 10, 15, 30], id: \.self) { Text("\(Int($0)) s").tag($0) } }
            Picker("Skip forward", selection: $forward) { ForEach([10.0, 15, 30, 45, 60], id: \.self) { Text("\(Int($0)) s").tag($0) } }
            Toggle("Play next in Up Next automatically", isOn: $autoNext)
            Text("Per-show speed and intro/outro skipping are in each show's settings.").font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Playback")
        .onChange(of: speed) { model.applyPlaybackSettings() }
        .onChange(of: back) { model.applyPlaybackSettings() }
        .onChange(of: forward) { model.applyPlaybackSettings() }
        .onChange(of: autoNext) { model.applyPlaybackSettings() }
    }
}

struct StorageSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(DownloadManager.self) private var downloads
    @AppStorage(SettingsKey.removeAfterPlayed) private var removeAfterPlayed = true
    @AppStorage(SettingsKey.autoCaptions) private var autoCaptions = false
    @State private var confirm = false

    var body: some View {
        Form {
            LabeledContent("Used", value: ByteCountFormatter.string(fromByteCount: downloads.usedBytes(), countStyle: .file))
            Toggle("Remove downloads after played", isOn: $removeAfterPlayed)
            Button("Remove all downloads", role: .destructive) { confirm = true }
            #if os(iOS) || os(macOS)
            Section {
                Toggle("Create captions automatically", isOn: $autoCaptions)
            } footer: {
                Text("For downloaded episodes without a transcript, made on this device; the audio never leaves it. The first time, your device downloads the speech model for the language from Apple. Some languages aren't available.")
            }
            #endif
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Downloads & storage")
        .confirmationDialog("Remove all downloaded episodes?", isPresented: $confirm) {
            Button("Remove all", role: .destructive) {
                for ep in model.store.downloaded() { downloads.remove(ep) }
                model.libraryVersion += 1
            }
        }
    }
}

// MARK: Language

/// Settings › Language: the language the app is using, and a way to Apple's own per-app language setting
/// (iOS: the app's page in Settings; macOS: System Settings › General › Language & Region › Applications).
/// The app follows the device language by default; there is no switcher of its own.
struct LanguageRow: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(Self.settingsURL) } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    Text(verbatim: Self.currentLanguage)
                    Image(systemName: "arrow.up.forward.app").imageScale(.small).accessibilityHidden(true)
                }
                .foregroundStyle(.secondary)
            } label: {
                SettingsLabel("Language", icon: "globe", color: Color(hex: 0x1971C2)).foregroundStyle(.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Opens Settings, where you can choose this app's language"))
        .accessibilityIdentifier("settings-language")
    }

    /// The localisation the system picked for this app, named in that language, such as “Ελληνικά”.
    static var currentLanguage: String {
        let id = Bundle.main.preferredLocalizations.first ?? "en"
        let name = Locale(identifier: id).localizedString(forIdentifier: id) ?? id
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    static var settingsURL: URL {
        #if os(iOS)
        URL(string: UIApplication.openSettingsURLString)!
        #else
        URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!
        #endif
    }
}
