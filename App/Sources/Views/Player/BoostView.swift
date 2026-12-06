import SwiftUI
import PodcastCore

/// Boost: who receives what, an amount, an optional message, then a hand-off to the listener's own wallet.
/// Non-custodial and third-party-free: Lightning addresses open as `lightning:` links in the wallet app;
/// keysend-only recipients show their node details to copy. Nothing is paid by this app.
struct BoostSheet: View {
    let value: ValueBlock
    let funding: [FundingLink]
    let showTitle: String
    let episodeTitle: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(SettingsKey.v4vBoostSats) private var defaultSats = 1000
    @AppStorage(SettingsKey.v4vWalletURI) private var walletURI = ""
    @State private var sats = 0
    @State private var message = ""
    @State private var notice: String?

    private var presets: [Int] { Array(Set([100, 500, 1000, 2100, 5000, defaultSats])).sorted() }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Amount", selection: $sats) {
                        ForEach(presets, id: \.self) { Text("\($0) sats").tag($0) }
                    }
                    .pickerStyle(.menu)
                    Stepper("\(sats) sats", value: $sats, in: 10...1_000_000, step: 100)
                    TextField("Message (optional)", text: $message, axis: .vertical)
                        .lineLimit(1...3)
                } header: { Text("Your boost") }

                Section {
                    ForEach(Array(value.shares().enumerated()), id: \.offset) { _, share in
                        RecipientRow(recipient: share.recipient, sats: Int((Double(sats) * share.fraction).rounded()),
                                     pay: { pay(share.recipient, amount: Int((Double(sats) * share.fraction).rounded())) })
                    }
                } header: { Text("Who receives what") } footer: {
                    Text("Splits are set by the publisher in the feed. \(value.type.capitalized) · \(value.method).")
                }

                Section {
                    Button { boostMain() } label: {
                        Label("Boost \(sats) sats with your wallet", systemImage: "bolt.fill").frame(maxWidth: .infinity)
                    }
                    .prominentButton()
                    .accessibilityIdentifier("boost-with-wallet")
                    Text(notice ?? String(localized: "Opens your own wallet app. This app never holds money or sees payments."))
                        .font(.caption).foregroundStyle(theme.secondaryText)
                }

                if !funding.isEmpty {
                    Section("Other ways to support") {
                        ForEach(funding, id: \.self) { f in
                            Link(destination: f.url) { Label(f.displayTitle, systemImage: "heart") }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle("Boost")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("boost-close") } }
            .onAppear { if sats == 0 { sats = defaultSats } }
        }
    }

    /// The largest non-fee recipient gets the hand-off; the rest are listed to pay or copy individually.
    private func boostMain() {
        let main = value.recipients.filter { !$0.isFee }.max(by: { $0.split < $1.split }) ?? value.recipients.first
        guard let r = main else { return }
        pay(r, amount: sats)
    }

    private func pay(_ r: ValueRecipient, amount: Int) {
        if r.address.contains("@") {
            let scheme = walletURI.isEmpty ? "lightning:" : walletURI
            if let url = URL(string: scheme + r.address) { openURL(url) }
            notice = message.isEmpty
                ? String(localized: "Opened your wallet for \(r.displayName). Enter \(amount) sats there to send.")
                : String(localized: "Opened your wallet for \(r.displayName). Enter \(amount) sats there and paste your message to send.")
            if !message.isEmpty { Clipboard.copy(message) }
        } else {
            Clipboard.copy(r.address)
            notice = String(localized: "Node key for \(r.displayName) copied. In your wallet, choose keysend and send \(amount) sats.")
        }
        var history = model.boostHistory
        history.insert(BoostRecord(date: Date(), showTitle: showTitle, episodeTitle: episodeTitle, sats: amount,
                                   message: message, recipient: r.displayName), at: 0)
        model.boostHistory = history
    }
}

private struct RecipientRow: View {
    let recipient: ValueRecipient
    let sats: Int
    let pay: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(recipient.displayName).font(.body.weight(.semibold)).lineLimit(1)
                Spacer()
                Text("\(sats) sats").font(.subheadline.monospacedDigit())
            }
            if recipient.address.contains("@") {
                HStack {
                    Text(recipient.address).font(.caption).foregroundStyle(theme.secondaryText).lineLimit(1)
                    Spacer()
                    Button("Pay", action: pay).glassButton().font(.caption.weight(.semibold))
                }
            } else {
                // Keysend: show node details to copy into a wallet that supports it.
                Text("Node \(recipient.address)", comment: "A Lightning node public key").font(.caption.monospaced()).foregroundStyle(theme.secondaryText)
                    .lineLimit(2).textSelection(.enabled)
                if let k = recipient.customKey, let v = recipient.customValue {
                    Text("Custom record \(k) = \(v)").font(.caption2.monospaced()).foregroundStyle(theme.secondaryText).textSelection(.enabled)
                }
                Button("Copy node key", action: pay).glassButton().font(.caption.weight(.semibold))
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A clear Boost button for shows and episodes that carry `podcast:value`.
struct BoostButton: View {
    let value: ValueBlock?
    let funding: [FundingLink]
    let showTitle: String
    let episodeTitle: String
    var compact = false
    var prominent = false
    @State private var open = false

    var body: some View {
        if let value {
            Button { open = true } label: {
                if compact { Image(systemName: "bolt.fill").frame(width: 44, height: 44) }
                else if prominent { Label("Boost via your wallet", systemImage: "bolt.fill").font(.subheadline.weight(.semibold)) }
                else { Label("Boost", systemImage: "bolt.fill").font(.subheadline.weight(.semibold)) }
            }
            .modifier(BoostStyle(prominent: prominent))
            .accessibilityLabel("Boost")
            .accessibilityIdentifier("boost-button")
            .sheet(isPresented: $open) {
                BoostSheet(value: value, funding: funding, showTitle: showTitle, episodeTitle: episodeTitle)
                    .presentationDetents([.medium, .large])
            }
        }
    }
}

private struct BoostStyle: ViewModifier {
    let prominent: Bool
    func body(content: Content) -> some View {
        if prominent { content.prominentButton() } else { content.glassButton() }
    }
}

extension ValueRecipient {
    /// The recipient's name from the feed (or a fallback when the feed gives none), marked when it is a fee.
    var displayName: String {
        let shown = name.isEmpty || name == "Recipient" ? String(localized: "Recipient", comment: "A Value 4 Value recipient with no name in the feed") : name
        return isFee ? String(localized: "\(shown) (fee)", comment: "A Value 4 Value recipient that takes a fee") : shown
    }
}

extension FundingLink {
    /// The publisher's link text, or a plain “Support” when the feed gives none.
    var displayTitle: String {
        title.isEmpty || title == "Support" ? String(localized: "Support", comment: "A funding link with no text in the feed") : title
    }
}

extension PodcastPerson {
    /// The Podcasting 2.0 role in the listener's language; a role outside the common ones stays as the publisher wrote it.
    var localizedRole: String {
        switch role.lowercased() {
        case "host": String(localized: "Host", comment: "Podcast credit role")
        case "co-host", "cohost": String(localized: "Co-host", comment: "Podcast credit role")
        case "guest": String(localized: "Guest", comment: "Podcast credit role")
        case "producer": String(localized: "Producer", comment: "Podcast credit role")
        case "editor": String(localized: "Editor", comment: "Podcast credit role")
        default: role.capitalized
        }
    }
}
