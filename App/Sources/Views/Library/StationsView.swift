import SwiftUI
import SwiftData
import PodcastStore

/// Stations are custom playlists built from chosen shows, kept on this device.
struct StationsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(sort: \Station.createdAt) private var stations: [Station]
    @State private var creating = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: theme.usesCards ? 10 : 0) {
                if stations.isEmpty {
                    ContentUnavailableView {
                        Label("No stations", systemImage: "dot.radiowaves.left.and.right")
                    } description: {
                        Text("A station plays the newest episodes from the shows you pick.")
                    } actions: {
                        Button("New Station") { creating = true }.prominentButton()
                    }
                    .padding(.top, 60)
                }
                ForEach(stations) { station in
                    NavigationLink(value: Route.station(station.persistentModelID)) {
                        RowContainer {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(station.name).font(.headline)
                                Text("\(station.showFeedURLs.count) shows", comment: "Number of shows in a station; plural by count").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
        .skinBackdrop()
        .navigationTitle("Stations")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inlineLarge) // large title beside the toolbar pill, as in the mock-up
        #endif
        .toolbar { ToolbarItem { Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("New station") } }
        .sheet(isPresented: $creating) { StationEditor() }
    }
}

struct StationDetailView: View {
    let station: Station
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let _ = model.libraryVersion
        let shows = Set(station.showFeedURLs)
        let eps = model.store.episodes(station.includePlayed ? .all : .unplayed, limit: 500)
            .filter { shows.contains($0.show?.feedURLString ?? "") }
        ScrollView {
            LazyVStack(spacing: theme.usesCards ? 10 : 0) {
                ForEach(eps) { EpisodeRow(episode: $0) }
            }
            .padding(.horizontal, 20)
        }
        .skinBackdrop()
        .navigationTitle(station.name)
        .toolbar {
            ToolbarItem {
                Button("Play All") {
                    eps.forEach { model.store.enqueue($0) }
                    if let first = eps.first { model.play(first) }
                }
            }
        }
    }
}

struct StationEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var picked = Set<String>()
    @State private var includePlayed = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Toggle("Include played episodes", isOn: $includePlayed)
                Section("Shows") {
                    ForEach(model.store.allShows()) { show in
                        Button {
                            if picked.contains(show.feedURLString) { picked.remove(show.feedURLString) } else { picked.insert(show.feedURLString) }
                        } label: {
                            HStack {
                                Text(show.title)
                                Spacer()
                                if picked.contains(show.feedURLString) { Image(systemName: "checkmark") }
                            }
                        }
                        .accessibilityAddTraits(picked.contains(show.feedURLString) ? .isSelected : [])
                    }
                }
            }
            .formStyle(.grouped)
            .skinBackdrop()
            .navigationTitle("New station")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let s = Station(name: name.isEmpty ? String(localized: "Station", comment: "Default name for a new station") : name, showFeedURLs: Array(picked))
                        s.includePlayed = includePlayed
                        context.insert(s)
                        try? context.save()
                        dismiss()
                    }
                    .disabled(picked.isEmpty)
                }
            }
        }
    }
}
