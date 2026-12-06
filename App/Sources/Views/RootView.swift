import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import PodcastStore
import PodcastPlayback

enum AppTab: Hashable {
    case listenNow, library, stations, search
}

enum SidebarItem: Hashable {
    case listenNow, add
    case library(LibrarySection)
    case stations
    case show(String) // feed URL
}

enum LibrarySection: String, CaseIterable, Identifiable, Hashable {
    case podcasts, episodes, clips, downloads
    var id: String { rawValue }
    var title: String {
        switch self {
        case .podcasts: String(localized: "Podcasts", comment: "Library section")
        case .episodes: String(localized: "Episodes", comment: "Library section")
        case .clips: String(localized: "Clips", comment: "Library section")
        case .downloads: String(localized: "Downloads", comment: "Library section")
        }
    }
    var icon: String {
        switch self {
        case .podcasts: "square.grid.2x2"
        case .episodes: "list.bullet"
        case .clips: "scissors"
        case .downloads: "arrow.down.circle"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if usesSplitView { SplitRootView() } else { PhoneRootView() }
        }
        .sheet(isPresented: $model.showNowPlaying) {
            NowPlayingView()
                .presentationDragIndicator(.visible)
                // On iPad a page-sized sheet gives the chapters and transcript the screen's height.
                .presentationSizing(.page)
                #if os(macOS)
                .frame(minWidth: 520, idealWidth: 560, minHeight: 520, idealHeight: 720) // fits small windows; the panel list scrolls
                #endif
        }
        #if os(iOS)
        .sheet(isPresented: $model.showSettings) { NavigationStack { SettingsView() } }
        #endif
        .onOpenURL { url in
            Task {
                if url.isFileURL {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let r = await model.importOPML(data)
                        model.lastMessage = r.message
                    }
                } else if (try? await model.subscribe(to: url.absoluteString)) != nil {
                    model.lastMessage = String(localized: "Podcast added.")
                } else {
                    model.lastMessage = String(localized: "Couldn't add that podcast link.")
                }
            }
        }
        .alert("Notice", isPresented: Binding(get: { model.lastMessage != nil }, set: { if !$0 { model.lastMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.lastMessage ?? "") }
    }

    private var usesSplitView: Bool {
        #if os(macOS)
        true
        #else
        UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }
}

// MARK: iPhone

struct PhoneRootView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player
    @State private var tab: AppTab = .listenNow

    var body: some View {
        TabView(selection: $tab) {
            Tab("Listen Now", systemImage: "headphones", value: AppTab.listenNow) {
                NavigationStack { ListenNowView().routeDestinations() }
            }
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                NavigationStack { LibraryView().routeDestinations() }
            }
            Tab("Stations", systemImage: "dot.radiowaves.left.and.right", value: AppTab.stations) {
                NavigationStack { StationsView().routeDestinations() }
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack { SearchView().routeDestinations() }
            }
        }
        .onChange(of: model.searchRequested) { _, requested in
            if requested { tab = .search; model.searchRequested = false }
        }
        #if os(iOS)
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(MiniPlayerAccessory(isPlaying: player.episode != nil))
        #endif
        .background(SkinBackground().ignoresSafeArea())
    }
}

#if os(iOS)
/// The tab bar's bottom accessory. With the content merely empty, iOS still draws an empty glass capsule
/// above the tab bar, so on 26.1+ the accessory itself is switched off while nothing is loaded.
private struct MiniPlayerAccessory: ViewModifier {
    let isPlaying: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isPlaying) { MiniPlayerView() }
        } else {
            content.tabViewBottomAccessory { if isPlaying { MiniPlayerView() } }
        }
    }
}
#endif

// MARK: iPad and Mac

struct SplitRootView: View {
    @Environment(AppModel.self) private var model
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.theme) private var theme
    @State private var selection: SidebarItem? = .listenNow
    @State private var detailPath: [Route] = []

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label("Listen Now", systemImage: "headphones").tag(SidebarItem.listenNow).accessibilityIdentifier("sidebar-listen-now")
                Label("Search", systemImage: "magnifyingglass").tag(SidebarItem.add).accessibilityIdentifier("sidebar-search")
                Section("Library") {
                    ForEach(LibrarySection.allCases) { s in
                        Label(s.title, systemImage: s.icon).tag(SidebarItem.library(s)).accessibilityIdentifier("sidebar-\(s.rawValue)")
                    }
                    Label("Stations", systemImage: "dot.radiowaves.left.and.right").tag(SidebarItem.stations).accessibilityIdentifier("sidebar-stations")
                }
                let _ = model.libraryVersion
                ForEach(model.store.showsByCategory()) { group in
                    Section(group.category) {
                        ForEach(group.shows) { show in
                            Label {
                                Text(show.title).lineLimit(1)
                            } icon: {
                                ArtworkView(url: show.imageURL, title: show.title, size: 22, cornerRadius: 5)
                            }
                            .tag(SidebarItem.show(show.feedURLString))
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 250)
            // The sidebar column is narrow; past this size its labels broke mid-word. The detail column still grows.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                        .accessibilityIdentifier("settings-button")
                }
                #else
                ToolbarItem {
                    SettingsLink { Image(systemName: "gearshape") }.help("Settings")
                }
                #endif
            }
        } detail: {
            // The stack is the detail column's direct, unmodified root; destinations hang off its root view.
            NavigationStack(path: $detailPath) {
                detail
                    .routeDestinations()
                    .background(SkinBackground().ignoresSafeArea())
            }
        }
        // One bar across the window (like Music), outside the detail column, so pushed pages can't cover it.
        .safeAreaInset(edge: .bottom) {
            if player.episode != nil {
                MiniPlayerView(isWide: true)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
        }
        .onChange(of: selection) { detailPath = [] }
        .onChange(of: model.searchRequested) { _, requested in
            if requested { selection = .add; model.searchRequested = false }
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .listenNow {
        case .listenNow: ListenNowView()
        case .add: SearchView()
        case let .library(section): LibraryView(fixedSection: section)
        case .stations: StationsView()
        case let .show(feed):
            if let url = URL(string: feed), let show = model.store.show(feedURL: url) { ShowDetailView(show: show) }
            else { ContentUnavailableView("Show not found", systemImage: "questionmark.circle") }
        }
    }
}
