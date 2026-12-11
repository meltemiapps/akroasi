import AppIntents
import Foundation
import PodcastCore

// App Intents for Siri, Shortcuts, Spotlight, the widgets and Control Center. Compiled into the app (iPhone, iPad,
// Mac) and the widget extension. Playback intents are `AudioPlaybackIntent`s: the system runs them in the app's
// process, in the background, so a widget button starts audio without opening the app. In the widget extension the
// actions are unavailable (`AKROASI_WIDGET`), and entity lookups read the shared snapshot instead of the library.

// MARK: Errors

enum AkroasiIntentError: Error, CustomLocalizedStringResourceConvertible {
    case nothingToPlay, showNotFound, stationNotFound, upNextEmpty, needsApp

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .nothingToPlay: "There's nothing to resume yet. Choose an episode in Akroasi first."
        case .showNotFound: "Show not found"
        case .stationNotFound: "Station not found"
        case .upNextEmpty: "Up Next is empty."
        case .needsApp: "Open Akroasi to do this."
        }
    }
}

// MARK: Entities

struct ShowEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Show")
    static let defaultQuery = ShowQuery()

    /// The show's feed URL.
    var id: String
    var title: String

    /// The title as the feed gives it (not looked up in the string catalog).
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: LocalizedStringResource(stringLiteral: title)) }
}

struct StationEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Station")
    static let defaultQuery = StationQuery()

    /// The station's UUID.
    var id: String
    var title: String

    /// The title as the feed gives it (not looked up in the string catalog).
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: LocalizedStringResource(stringLiteral: title)) }
}

/// Followed shows, matched by title in any script (Greek titles match without accents).
struct ShowQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ShowEntity] {
        let all = await IntentLibrary.shows()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [ShowEntity] {
        TitleMatch.ranked(await IntentLibrary.shows(), query: string) { $0.title }
    }

    /// Favourites first, then the rest by title.
    func suggestedEntities() async throws -> [ShowEntity] { await IntentLibrary.shows() }
}

struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        let all = await IntentLibrary.stations()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        TitleMatch.ranked(await IntentLibrary.stations(), query: string) { $0.title }
    }

    func suggestedEntities() async throws -> [StationEntity] { await IntentLibrary.stations() }
}

/// Where entity lookups come from: the library in the app, the shared snapshot's favourites in the widget.
enum IntentLibrary {
    @MainActor static func shows() -> [ShowEntity] {
        #if AKROASI_WIDGET
        return (SharedSnapshotStore.appGroup()?.read()?.favourites ?? []).filter { $0.kind == .show }
            .map { ShowEntity(id: $0.id, title: $0.title) }
        #else
        return IntentActions.shared.showEntities()
        #endif
    }

    @MainActor static func stations() -> [StationEntity] {
        #if AKROASI_WIDGET
        return (SharedSnapshotStore.appGroup()?.read()?.favourites ?? []).filter { $0.kind == .station }
            .map { StationEntity(id: $0.id, title: $0.title) }
        #else
        return IntentActions.shared.stationEntities()
        #endif
    }

    /// The app's actions; in the widget extension the system runs playback intents in the app instead.
    @MainActor static func actions() throws -> IntentActions {
        #if AKROASI_WIDGET
        throw AkroasiIntentError.needsApp
        #else
        return IntentActions.shared
        #endif
    }
}

#if AKROASI_WIDGET
/// Stand-in so the shared intents compile in the widget extension; never used there.
@MainActor struct IntentActions {
    func resume() throws {}
    func togglePlayPause() throws {}
    func playLatest(feedURL: String) throws {}
    func playUpNext() throws {}
    func playStation(id: String) throws {}
    func play(episodeKey: String) throws {}
    func toggleFavourite(feedURL: String) throws -> Bool { false }
    func skipForward() {}
    func skipBack() {}
}
#endif

// MARK: Playback intents

struct ResumePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Resume Akroasi"
    static let description = IntentDescription("Carries on with the episode you were listening to.")

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().resume()
        return .result()
    }
}

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Pauses Akroasi, or carries on where you stopped.")

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().togglePlayPause()
        return .result()
    }
}

struct PlayLatestEpisodeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Latest Episode"
    static let description = IntentDescription("Plays the newest episode of a show you follow that you haven't finished.")

    @Parameter(title: "Show") var show: ShowEntity

    init() {}
    init(show: ShowEntity) { self.show = show }

    static var parameterSummary: some ParameterSummary { Summary("Play the latest \(\.$show)") }

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().playLatest(feedURL: show.id)
        return .result()
    }
}

struct PlayUpNextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Up Next"
    static let description = IntentDescription("Plays the first episode in Up Next.")

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().playUpNext()
        return .result()
    }
}

struct PlayStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Station"
    static let description = IntentDescription("Plays a station's episodes, newest first.")

    @Parameter(title: "Station") var station: StationEntity

    init() {}
    init(station: StationEntity) { self.station = station }

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$station)") }

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().playStation(id: station.id)
        return .result()
    }
}

/// Plays one episode by its key; used by widget rows, not offered in Shortcuts.
struct PlayEpisodeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Episode"
    static let isDiscoverable = false

    @Parameter(title: "Episode") var episodeKey: String

    init() {}
    init(episodeKey: String) { self.episodeKey = episodeKey }

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().play(episodeKey: episodeKey)
        return .result()
    }
}

struct SkipForwardIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Skip Forward"
    static let description = IntentDescription("Skips forward by your skip interval.")

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().skipForward()
        return .result()
    }
}

struct SkipBackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Skip Back"
    static let description = IntentDescription("Skips back by your skip interval.")

    @MainActor func perform() async throws -> some IntentResult {
        try IntentLibrary.actions().skipBack()
        return .result()
    }
}

// MARK: Library intents

struct ToggleFavouriteIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Favourite"
    static let description = IntentDescription("Adds a show to your favourites, or removes it.")

    @Parameter(title: "Show") var show: ShowEntity

    init() {}
    init(show: ShowEntity) { self.show = show }

    static var parameterSummary: some ParameterSummary { Summary("Toggle favourite for \(\.$show)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let on = try IntentLibrary.actions().toggleFavourite(feedURL: show.id)
        return .result(dialog: on ? "Added \(show.title) to Favourites." : "Removed \(show.title) from Favourites.")
    }
}

// MARK: Siri phrases

#if !AKROASI_WIDGET
struct AkroasiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ResumePlaybackIntent(), phrases: [
            "Resume \(.applicationName)",
            "Carry on listening in \(.applicationName)",
            "Continue my podcast in \(.applicationName)"
        ], shortTitle: "Resume", systemImageName: "play.fill")
        AppShortcut(intent: PlayLatestEpisodeIntent(), phrases: [
            "Play the latest \(\.$show) in \(.applicationName)",
            "Play the new \(\.$show) episode in \(.applicationName)",
            "Play \(\.$show) in \(.applicationName)"
        ], shortTitle: "Play Latest Episode", systemImageName: "sparkles")
        AppShortcut(intent: PlayUpNextIntent(), phrases: [
            "Play my Up Next in \(.applicationName)",
            "Play Up Next in \(.applicationName)"
        ], shortTitle: "Play Up Next", systemImageName: "text.line.first.and.arrowtriangle.forward")
        AppShortcut(intent: PlayStationIntent(), phrases: [
            "Play the \(\.$station) station in \(.applicationName)",
            "Play station \(\.$station) in \(.applicationName)"
        ], shortTitle: "Play Station", systemImageName: "dot.radiowaves.left.and.right")
        AppShortcut(intent: ToggleFavouriteIntent(), phrases: [
            "Favourite \(\.$show) in \(.applicationName)",
            "Add \(\.$show) to my favourites in \(.applicationName)"
        ], shortTitle: "Toggle Favourite", systemImageName: "star")
        AppShortcut(intent: SkipForwardIntent(), phrases: [
            "Skip forward in \(.applicationName)"
        ], shortTitle: "Skip Forward", systemImageName: "goforward")
        AppShortcut(intent: SkipBackIntent(), phrases: [
            "Skip back in \(.applicationName)"
        ], shortTitle: "Skip Back", systemImageName: "gobackward")
    }
}
#endif
