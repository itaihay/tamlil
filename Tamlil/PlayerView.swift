import SwiftUI
import TamlilCore

/// Show the place in one Recording and the controls to play it, which are there
/// whether it is the one that is heard or not.
struct PlayerView: View {
  /// How far the two buttons skip, in seconds.
  private static let skip: TimeInterval = 15

  let player: Player
  let recording: PlayableRecording

  /// Where the audio of the Recording is.
  let file: URL

  var body: some View {
    VStack(spacing: 4) {
      if player.hasFailed(recording) { PlaybackFailureText() }
      PlaceSlider(player: player, recording: recording)
      // On two lines where the text is too large for one.
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 24) {
          buttons
          SpeedMenu(player: player)
        }
        VStack(spacing: 4) {
          HStack(spacing: 24) { buttons }
          SpeedMenu(player: player)
        }
      }
    }
    // Large enough, and beyond it there would be no room for the text below.
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .task(id: recording) { await player.learnLength(of: recording, in: file) }
  }

  @ViewBuilder private var buttons: some View {
    PlayerButton(title: "Skip Back 15 Seconds", systemImage: "gobackward.15") {
      player.skip(by: -Self.skip, in: recording)
    }
    .font(.title3)
    PlayPauseButton(isPlaying: player.isPlaying(recording)) {
      player.play(recording, in: file)
    } pause: {
      player.pause()
    }
    .font(.title)
    PlayerButton(title: "Skip Forward 15 Seconds", systemImage: "goforward.15") {
      player.skip(by: Self.skip, in: recording)
    }
    .font(.title3)
  }
}

/// Show how far one Recording has been played and how long it is, with a slider
/// that moves to any point of it.
///
/// It is a view of its own because it changes many times a second, and the menu
/// beside it would be disturbed while it is open.
private struct PlaceSlider: View {
  /// How far one swipe moves with VoiceOver, as a part of the Recording, and the
  /// least it does in seconds.
  private static let swipePart = 0.05
  private static let shortestSwipe: TimeInterval = 5

  let player: Player
  let recording: PlayableRecording

  /// Whether the person has hold of the slider, and where they have it. What is
  /// heard moves once they let go.
  @State private var isDragging = false
  @State private var dragged: TimeInterval?

  /// Where the slider stands.
  private var place: TimeInterval { dragged ?? player.place(in: recording) }

  var body: some View {
    let length = player.length(of: recording)

    VStack(spacing: 4) {
      slider(length: length ?? 0)
      HStack {
        Text(Segment.timestamp(place))
        Spacer()
        Text(length.map(Segment.timestamp) ?? "–:––")
      }
      .font(.footnote)
      .monospacedDigit()
      .foregroundStyle(.secondary)
      // The slider tells it.
      .accessibilityHidden(true)
    }
  }

  private func slider(length: TimeInterval) -> some View {
    Slider(
      value: Binding {
        place
      } set: {
        if isDragging { dragged = $0 } else { player.move(to: $0, in: recording) }
      },
      // It has to have some length, even before that is known.
      in: 0...max(length, 1)
    ) { isDragging in
      self.isDragging = isDragging
      guard !isDragging, let dragged else { return }
      player.move(to: dragged, in: recording)
      self.dragged = nil
    }
    .disabled(length == 0)
    // An element of its own, because a slider tells VoiceOver a percentage and
    // moves by a tenth, which is a long way in a long Recording.
    .accessibilityElement()
    .accessibilityLabel("Position")
    .accessibilityValue(
      length > 0 ? "\(Self.spoken(place)) of \(Self.spoken(length))" : Self.spoken(place)
    )
    .accessibilityAddTraits(.updatesFrequently)
    .accessibilityAdjustableAction { direction in
      let step = max(length * Self.swipePart, Self.shortestSwipe)
      switch direction {
      case .increment: player.skip(by: step, in: recording)
      case .decrement: player.skip(by: -step, in: recording)
      @unknown default: break
      }
    }
  }

  /// Write `time` out in words, such as "3 minutes, 20 seconds".
  private static func spoken(_ time: TimeInterval) -> String {
    Duration.seconds(Int(time))
      .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
  }
}

/// Show how fast every Recording is played, and offer the other speeds.
private struct SpeedMenu: View {
  @Bindable var player: Player

  var body: some View {
    Menu {
      Picker("Speed", selection: $player.speed) {
        ForEach(PlaybackSpeed.allCases, id: \.self) { speed in
          Text(speed.label)
            .accessibilityLabel(speed.spokenLabel)
        }
      }
    } label: {
      Text(player.speed.label)
        .monospacedDigit()
        .fixedSize()
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
    }
    .accessibilityLabel("Speed")
    .accessibilityValue(player.speed.spokenLabel)
  }
}

/// Show what is playing or paused on every screen but its own: its name, which
/// opens it, a button to play or pause, and one that stops it.
struct PlayingBar: View {
  let player: Player
  let recording: PlayableRecording
  let name: String

  /// Called when the person asks for its screen, or `nil` for a shared Recording
  /// that is closed and still being saved, which has none until it is.
  let open: (() -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if player.hasFailed(recording) {
        PlaybackFailureText()
          .padding(.top, 8)
      }
      HStack(spacing: 8) {
        Button {
          open?()
        } label: {
          Text(name)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(open == nil)
        .accessibilityHint("Opens the recording that is playing or paused")
        PlayPauseButton(isPlaying: player.isPlaying) {
          player.resume()
        } pause: {
          player.pause()
        }
        PlayerButton(title: "Stop Playing", systemImage: "xmark") { player.stop() }
      }
    }
    .padding(.horizontal, 12)
    .background(.fill.tertiary, in: .rect(cornerRadius: 12))
    .padding(.horizontal)
    // Large enough, and beyond it there would be little left of the name.
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
  }
}

/// Offer to play or to pause, whichever is not the case.
private struct PlayPauseButton: View {
  let isPlaying: Bool
  let play: () -> Void
  let pause: () -> Void

  var body: some View {
    PlayerButton(
      title: isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill",
      action: isPlaying ? pause : play
    )
    // Keeps VoiceOver from talking over the beginning.
    .accessibilityAddTraits(isPlaying ? [] : .startsMediaSession)
  }
}

/// Show a button as its symbol alone, with room around it for a finger.
private struct PlayerButton: View {
  let title: String
  let systemImage: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .imageScale(.large)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(title)
  }
}

/// Say that a Recording can't be played, aloud too with VoiceOver, since it takes
/// the place of a sound the person is waiting for.
private struct PlaybackFailureText: View {
  private let message = "This recording can't be played."

  var body: some View {
    Text(message)
      .font(.callout)
      .foregroundStyle(.red)
      .onAppear { AccessibilityNotification.Announcement(message).post() }
  }
}
