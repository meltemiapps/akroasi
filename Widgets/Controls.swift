import WidgetKit
import SwiftUI
import AppIntents

/// Control Center: play/pause.
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.meltemiapps.akroasi.playpause") {
            ControlWidgetButton(action: TogglePlaybackIntent()) {
                Label("Play or Pause", systemImage: "playpause.fill")
            }
        }
        .displayName("Play or Pause")
        .description("Pauses Akroasi, or carries on where you stopped.")
    }
}

/// Control Center: resume the episode you were listening to.
struct ResumeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.meltemiapps.akroasi.resume") {
            ControlWidgetButton(action: ResumePlaybackIntent()) {
                Label("Resume Akroasi", systemImage: "headphones")
            }
        }
        .displayName("Resume Akroasi")
        .description("Carries on with the episode you were listening to.")
    }
}

@main
struct AkroasiWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        FavouritesWidget()
        PlayPauseControl()
        ResumeControl()
    }
}
