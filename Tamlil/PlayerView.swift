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

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.close) {
      if player.hasFailed(recording) { PlaybackFailureText() }
      if typeSize.isAccessibilitySize {
        // One below the other, where the text is too large for the slider to have any
        // length beside it.
        PlaceSlider(player: player, recording: recording, isStacked: true)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: Theme.Distance.buttons) {
            skipBack
            playButton
            skipForward
            SpeedMenu(player: player)
          }
          VStack(spacing: Theme.Distance.close) {
            HStack(spacing: Theme.Distance.buttons) {
              skipBack
              playButton
              skipForward
            }
            SpeedMenu(player: player, alignment: .center)
          }
        }
        .frame(maxWidth: .infinity)
      } else {
        // The first line is all it takes to listen. What it skips is below the slider.
        HStack(alignment: .top, spacing: Theme.Distance.besideText) {
          playButton
          VStack(spacing: 0) {
            PlaceSlider(player: player, recording: recording, isStacked: false)
              .frame(minHeight: Theme.Distance.touchTarget)
            HStack(spacing: Theme.Distance.buttons) {
              skipBack
              skipForward
            }
          }
          SpeedMenu(player: player)
        }
      }
    }
    .task(id: recording) { await player.learnLength(of: recording, in: file) }
  }

  private var playButton: some View {
    PlayPauseButton(isPlaying: player.isPlaying(recording), isFilled: true) {
      player.play(recording, in: file)
    } pause: {
      player.pause()
    }
  }

  private var skipBack: some View {
    PlayerButton(title: "Skip Back 15 Seconds", systemImage: "gobackward.15") {
      player.skip(by: -Self.skip, in: recording)
    }
  }

  private var skipForward: some View {
    PlayerButton(title: "Skip Forward 15 Seconds", systemImage: "goforward.15") {
      player.skip(by: Self.skip, in: recording)
    }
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

  /// Whether the two times are below the slider, and not at its ends.
  let isStacked: Bool

  /// Whether the person has hold of the slider, and where they have it. What is
  /// heard moves once they let go.
  @State private var isDragging = false
  @State private var dragged: TimeInterval?

  /// Where the slider stands.
  private var place: TimeInterval { dragged ?? player.place(in: recording) }

  var body: some View {
    let length = player.length(of: recording)

    if isStacked {
      VStack(spacing: Theme.Distance.rowLines) {
        slider(length: length ?? 0)
        HStack {
          time(place)
          Spacer()
          time(length)
        }
      }
    } else {
      HStack(spacing: Theme.Distance.besideText) {
        ZStack(alignment: .leading) {
          // As wide as it will get, or the slider would become shorter on the way.
          time(length)
            .hidden()
          time(place)
        }
        slider(length: length ?? 0)
        time(length)
      }
    }
  }

  /// Show one of the times at the ends, which the slider tells VoiceOver.
  private func time(_ time: TimeInterval?) -> some View {
    Text(time.map(Segment.timestamp) ?? "–:––")
      .font(Theme.Style.time)
      .foregroundStyle(Theme.ink2)
      .fixedSize()
      .accessibilityHidden(true)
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

  /// Where the speed stands in the room that is left for the widest.
  var alignment = Alignment.trailing

  var body: some View {
    Menu {
      Picker("Speed", selection: $player.speed) {
        ForEach(PlaybackSpeed.allCases, id: \.self) { speed in
          Text(speed.label)
            .accessibilityLabel(speed.spokenLabel)
        }
      }
    } label: {
      // As wide as the widest, or the slider would become longer with another speed.
      ZStack(alignment: alignment) {
        ForEach(PlaybackSpeed.allCases, id: \.self) { speed in
          Text(speed.label)
            .hidden()
        }
        Text(player.speed.label)
          .foregroundStyle(Theme.blue)
      }
      .font(Theme.Style.speed)
      .fixedSize()
      .frame(minWidth: Theme.Distance.touchTarget, minHeight: Theme.Distance.touchTarget)
      .contentShape(.rect)
    }
    .accessibilityLabel("Speed")
    .accessibilityValue(player.speed.spokenLabel)
  }
}

/// Show what is playing or paused wherever its player is not in view: its name, which leads
/// to it, a button to play or pause, and one that stops it. Its background is flat and not of
/// glass, since it stands on the page and nothing scrolls behind it.
struct PlayingBar: View {
  let player: Player
  let recording: PlayableRecording
  let name: String

  /// What tapping the name does, for VoiceOver.
  let hint: String

  /// Called when the person taps the name: opens the Recording or, on its own page, goes back
  /// to the player. It is `nil` for a shared Recording that is closed and still being saved,
  /// which has no page until it is.
  let open: (() -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if player.hasFailed(recording) {
        PlaybackFailureText()
          .padding(.top, Theme.Distance.close)
      }
      HStack(spacing: Theme.Distance.close) {
        Button {
          open?()
        } label: {
          Text(name)
            .font(Theme.Style.playingName)
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .frame(
              maxWidth: .infinity, minHeight: Theme.Distance.touchTarget, alignment: .leading
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(open == nil)
        // The buttons beside it say only what they do.
        .accessibilityValue(player.isPlaying ? "Playing" : "Paused")
        .accessibilityHint(hint)
        PlayPauseButton(isPlaying: player.isPlaying, isFilled: false) {
          player.resume()
        } pause: {
          player.pause()
        }
        PlayerButton(title: "Stop Playing", systemImage: "xmark") { player.stop() }
      }
    }
    .padding(.leading, Theme.Distance.playingInset)
    .padding(.trailing, Theme.Distance.playingEnd)
    .background(Theme.fill, in: .rect(cornerRadius: Theme.Corner.playing))
    // Large enough, and beyond it there would be little left of the name.
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
  }
}

/// Offer to play or to pause, whichever is not the case.
private struct PlayPauseButton: View {
  let isPlaying: Bool

  /// Whether it is the main button, on blue.
  let isFilled: Bool

  let play: () -> Void
  let pause: () -> Void

  var body: some View {
    PlayerButton(
      title: isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill",
      isFilled: isFilled, action: isPlaying ? pause : play
    )
    // Keeps VoiceOver from talking over the beginning.
    .accessibilityAddTraits(isPlaying ? [] : .startsMediaSession)
  }
}

/// Show a button as its symbol alone, with room around it for a finger.
private struct PlayerButton: View {
  let title: String
  let systemImage: String

  /// Whether it is on a circle of blue.
  var isFilled = false

  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(Theme.Style.playerSymbol)
        .foregroundStyle(isFilled ? Theme.onBlue : Theme.blue)
        // On a circle however large the symbol is.
        .padding(isFilled ? Theme.Distance.close : 0)
        .frame(minWidth: Theme.Distance.touchTarget, minHeight: Theme.Distance.touchTarget)
        .background {
          if isFilled {
            Circle()
              .fill(Theme.blueFill)
          }
        }
        .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(title)
  }
}

/// Say that a Recording can't be played, with the symbol of a warning, and aloud too with
/// VoiceOver, since it takes the place of a sound the person is waiting for.
private struct PlaybackFailureText: View {
  private let message = "This recording can't be played."

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.close) {
      Image(systemName: "exclamationmark.circle")
        .foregroundStyle(Theme.warning)
        .accessibilityHidden(true)
      Text(message)
        .foregroundStyle(Theme.ink)
    }
    .font(Theme.Style.notice)
    .onAppear { AccessibilityNotification.Announcement(message).post() }
  }
}
