import SwiftUI
import SwiftData
import PodcastStore
import PodcastCore

/// Value-based navigation shared by the iPhone tabs and the iPad/Mac detail column. Links push a Route;
/// the stack's root resolves it, so pushes always land in the NavigationStack that owns the path.
enum Route: Hashable {
    case show(PersistentIdentifier)
    case episode(PersistentIdentifier)
    case station(PersistentIdentifier)
    case preview(DirectoryResult)
    case addByLink
    case importList
}

extension View {
    /// Attach once, on the root view of each NavigationStack.
    func routeDestinations() -> some View {
        navigationDestination(for: Route.self) { RouteDestination(route: $0) }
    }
}

private struct RouteDestination: View {
    let route: Route
    @Environment(\.modelContext) private var context

    var body: some View {
        switch route {
        case let .show(id):
            if let show = context.model(for: id) as? Show { ShowDetailView(show: show) } else { missing }
        case let .episode(id):
            if let episode = context.model(for: id) as? Episode { EpisodeDetailView(episode: episode) } else { missing }
        case let .station(id):
            if let station = context.model(for: id) as? Station { StationDetailView(station: station) } else { missing }
        case let .preview(result):
            DirectoryPreviewView(result: result)
        case .addByLink:
            AddPodcastView()
        case .importList:
            ImportListView()
        }
    }

    private var missing: some View {
        ContentUnavailableView("No longer available", systemImage: "questionmark.circle")
    }
}
