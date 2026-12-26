import SwiftUI
import TamlilCore

/// What every screen needs to show the Recording that is playing or paused.
struct Playing {
  let player: Player

  /// Return the name of a Recording.
  let name: @MainActor (PlayableRecording) -> String

  /// Return what opens the screen of a Recording, or `nil` if it has none now, as for a
  /// shared one that is closed and still being saved.
  let open: @MainActor (PlayableRecording) -> (() -> Void)?
}

private struct PlayingKey: EnvironmentKey {
  static var defaultValue: Playing? { nil }
}

extension EnvironmentValues {
  /// What is playing, which every screen shows at its bottom, with `playingAtBottom()`.
  var playing: Playing? {
    get { self[PlayingKey.self] }
    set { self[PlayingKey.self] = newValue }
  }
}

/// The player of its own that a screen has, for the Recording it shows.
struct OwnPlayer {
  let recording: PlayableRecording

  /// Whether it is in view, and not scrolled away with the page it is on.
  let isInView: Bool

  /// Brings it into view.
  let show: () -> Void
}

extension View {
  /// Show what is playing or paused in a small bar at the bottom of this screen, above
  /// the system's bar and whatever is given a place there after this.
  ///
  /// `own` is the player this screen has itself. While that is in view and is the one that
  /// is heard, there is no bar.
  ///
  /// `isOnRaised` says that the screen has the background of a sheet.
  func playingAtBottom(besides own: OwnPlayer? = nil, isOnRaised: Bool = false) -> some View {
    modifier(PlayingAtBottom(own: own, isOnRaised: isOnRaised))
  }
}

private struct PlayingAtBottom: ViewModifier {
  let own: OwnPlayer?
  let isOnRaised: Bool

  @Environment(\.playing) private var playing

  func body(content: Content) -> some View {
    // In the safe area, so that the last lines can be scrolled clear of it.
    content.safeAreaInset(edge: .bottom, spacing: 0) {
      if let playing, let recording = playing.player.current {
        let isOwn = recording == own?.recording
        if !isOwn || own?.isInView == false {
          PlayingBar(
            player: playing.player, recording: recording, name: playing.name(recording),
            hint: isOwn ? "Goes to the player" : "Opens the recording that is playing or paused",
            open: isOwn ? own?.show : playing.open(recording)
          )
          .padding(.horizontal, Theme.Distance.inset)
          .padding(.vertical, Theme.Distance.close)
          // Down to the edge of the screen, behind the system's bar too, or scraps of text
          // would show between the two.
          .background(isOnRaised ? Theme.raised : Theme.paper)
        }
      }
    }
  }
}
