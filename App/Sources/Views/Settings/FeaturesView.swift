import SwiftUI

/// Settings › About › Features: what Akroasi does, with what's new in this version first.
struct FeaturesView: View {
    private struct Feature: Identifiable {
        let id = UUID()
        let icon: String
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
    }

    var body: some View {
        Form {
            Section("New in 1.1") {
                ForEach(new) { row($0) }
            }
            Section("Listening") {
                ForEach(listening) { row($0) }
            }
            Section("Private and open") {
                ForEach(open) { row($0) }
            }
        }
        .formStyle(.grouped)
        .skinBackdrop()
        .navigationTitle("Features")
    }

    private func row(_ f: Feature) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.body.weight(.semibold))
                Text(f.detail).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: f.icon).foregroundStyle(.tint)
        }
        .accessibilityElement(children: .combine)
    }

    private let new: [Feature] = [
        Feature(icon: "star.fill", title: "Favourites", detail: "Star shows and stations to keep them at the top of your library."),
        Feature(icon: "square.grid.2x2", title: "Widgets and controls", detail: "Now Playing and Favourites on the Home Screen and Lock Screen, and play controls in Control Centre."),
        Feature(icon: "mic", title: "Siri and Shortcuts", detail: "Resume, play a show's latest episode or a station, and skip, by voice or in Shortcuts."),
        Feature(icon: "captions.bubble", title: "Captions on this device", detail: "For episodes without a transcript: made on your iPhone, iPad or Mac, and the audio never leaves it."),
        Feature(icon: "applewatch", title: "Apple Watch", detail: "A remote for your iPhone, with chapters, Digital Crown volume and complications."),
        Feature(icon: "appletv", title: "Apple TV", detail: "Your library on the big screen, kept in step through your iCloud."),
        Feature(icon: "carplay", title: "CarPlay", detail: "Up Next, your shows, downloads and stations on the car's screen, with chapters in Now Playing.")
    ]

    private let listening: [Feature] = [
        Feature(icon: "list.bullet.rectangle", title: "Chapters and transcripts", detail: "Jump between chapters; transcripts follow the audio and can be searched."),
        Feature(icon: "text.line.first.and.arrowtriangle.forward", title: "Up Next and stations", detail: "Your queue, and playlists built from the shows you choose."),
        Feature(icon: "gauge.with.dots.needle.67percent", title: "Speed, skips and sleep timer", detail: "Per-show speed and intro and outro skipping."),
        Feature(icon: "arrow.down.circle", title: "Downloads", detail: "Listen offline; downloads can go once played."),
        Feature(icon: "scissors", title: "Clips", detail: "Keep the moments you want to remember.")
    ]

    private let open: [Feature] = [
        Feature(icon: "hand.raised", title: "No account, no tracking", detail: "No analytics and no servers of ours. Every network request is listed in the app."),
        Feature(icon: "bolt", title: "Podcasting 2.0 and Value 4 Value", detail: "Credits, soundbites and boosts through your own wallet."),
        Feature(icon: "chevron.left.forwardslash.chevron.right", title: "Open source", detail: "Import and export OPML, or add any show by its RSS link.")
    ]
}
