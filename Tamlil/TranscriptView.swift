import SwiftUI
import TamlilCore
import UIKit

/// Show a Transcript, with or without timestamps, and the two ways of taking
/// it out of the app, with room beside them for whatever else can be done.
///
/// Copy and Share give the lines that are on screen, with or without timestamps
/// as they are there, but without the highlights of a search.
///
/// Playing can start from any line. While the Recording is playing or paused, the
/// line being heard is marked, and while it plays the text follows it: it scrolls
/// to keep that line in view. Scrolling by hand, searching and selecting text end
/// that at once, and only the person's asking for it starts it again.
struct TranscriptView<Actions: View>: View {
  let transcript: Transcript
  let player: Player

  /// The Recording it was made from, and where the audio of that is.
  let recording: PlayableRecording
  let file: URL

  let includesTimestamps: Bool

  /// The words to search for from the start, if the person came here from a
  /// search that found them in this Transcript.
  var openingWords: String?

  /// Called when the person shows or hides the timestamps, with whether they
  /// are to be included from then on.
  let includeTimestamps: (Bool) -> Void

  /// What else can be done with it, which is offered even when no speech was
  /// found and there is no text to take.
  @ViewBuilder let actions: Actions

  /// The search that is on, if any.
  @State private var search: TranscriptSearch?

  /// Whether what is shown first was decided, which happens once.
  @State private var hasOpened = false

  @State private var position = ScrollPosition(idType: Int.self)

  @State private var heard = HeardLine()

  /// Whether the text moves along with what is heard. It does from the start,
  /// so that it follows once the person presses play, until they go to another
  /// place in it. From then on pressing play leaves the text where it is.
  @State private var isFollowing = true

  @FocusState private var isTyping: Bool

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reducesMotion

  /// Where in the view the line being heard is put: near the top, to leave the lines
  /// that come next in view. Very large text starts at the very top, because one
  /// line may be taller than the view.
  private var followingAnchor: UnitPoint {
    typeSize.isAccessibilitySize ? .top : UnitPoint(x: 0.5, y: 0.25)
  }

  var body: some View {
    if transcript.segments.isEmpty {
      VStack(spacing: 16) {
        Text("No speech found.")
        actions
          .buttonStyle(.bordered)
      }
    } else {
      VStack(spacing: 16) {
        if let current = search {
          TranscriptSearchBar(
            search: Binding {
              search ?? current
            } set: {
              // The field may still report its text while the search closes.
              if search != nil { search = $0 }
            }, isTyping: $isTyping
          ) { steps in
            // Whoever steps through the Matches has done typing.
            isTyping = false
            isFollowing = false
            search?.move(by: steps)
            showCurrentMatch(animated: true)
          } close: {
            search = nil
          }
        }

        lines

        // Out of the way of the keyboard, which leaves little room for the
        // lines as it is.
        if !isTyping {
          let buttons = Group {
            Button(
              includesTimestamps ? "Hide Timestamps" : "Show Timestamps", systemImage: "clock"
            ) {
              includeTimestamps(!includesTimestamps)
            }
            CopyAndShareButtons(transcript: transcript, includesTimestamps: includesTimestamps)
            actions
          }
          .buttonStyle(.bordered)

          if typeSize.isAccessibilitySize {
            // Symbols on one line, since words this large would leave no room for
            // the text.
            HStack(spacing: 8) { buttons }
              .labelStyle(.iconOnly)
              .dynamicTypeSize(...DynamicTypeSize.accessibility1)
          } else {
            // Copy and Share between the others, because they do not all fit
            // beside each other on every phone.
            buttons
          }
        }
      }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button("Search", systemImage: "magnifyingglass") {
            if search == nil {
              search = TranscriptSearch(transcript, typed: "")
            } else {
              isTyping = true
            }
          }
        }
      }
      .onAppear {
        guard !hasOpened else {
          // Come back to from a screen that was opened above it.
          if search == nil, player.isPlaying(recording) {
            isFollowing = true
            followLineHeard(animated: false)
          }
          return
        }
        hasOpened = true
        heard.index = player.index(heardIn: transcript.segments, of: recording)
        if let openingWords {
          isFollowing = false
          search = TranscriptSearch(transcript, typed: openingWords)
          showCurrentMatch(animated: false)
        } else if player.isPlaying(recording) {
          followLineHeard(animated: false)
        }
      }
      .onChange(of: search?.typed) { old, new in
        // Only for what is typed here, and not when the search opens or closes.
        guard old != nil, new != nil else { return }
        isFollowing = false
        showCurrentMatch(animated: false)
      }
      .onChange(of: player.isPlaying(recording)) { _, isPlaying in
        if isPlaying { followLineHeard(animated: true) }
      }
    }
  }

  /// The Transcript, one line per Segment.
  private var lines: some View {
    ScrollView {
      // Lazy, and one view per line, because a Transcript may run to hours, and
      // so that a line can be scrolled to.
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(transcript.segments.indices, id: \.self) { index in
          TranscriptLine(
            segment: transcript.segments[index], index: index,
            includesTimestamp: includesTimestamps,
            highlights: search?.highlights(in: index) ?? TranscriptSearch.Highlights(),
            heard: heard
          ) {
            play(from: index)
          } select: {
            // The text must not move away from under the finger.
            isFollowing = false
          }
        }
      }
      .scrollTargetLayout()
    }
    .scrollPosition($position)
    .scrollDismissesKeyboard(.immediately)
    // Only a finger does this. What scrolls to a line is in another phase.
    .onScrollPhaseChange { _, phase in
      if phase == .interacting { isFollowing = false }
    }
    // The text is Hebrew, so it starts at the right edge whatever the
    // language of the interface around it.
    .environment(\.layoutDirection, .rightToLeft)
    .background {
      HeardLineReader(player: player, recording: recording, segments: transcript.segments) {
        heard.index = $0
        followLineHeard(animated: true)
      }
    }
    // Over the text, so that it does not move when the button comes and goes, but
    // with room below the last line, so that every line can be scrolled clear of it.
    .safeAreaInset(edge: .bottom) {
      if player.isPlaying(recording), !isFollowing {
        Button("Follow Along", systemImage: "waveform") {
          isFollowing = true
          followLineHeard(animated: true)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .accessibilityHint("Goes to the line being heard and keeps it in view")
        // Large enough, and beyond it there would be little left of the text.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
      }
    }
  }

  /// Play from the start of the line at `index`, whatever is playing now, and
  /// follow from there.
  private func play(from index: Int) {
    player.play(recording, in: file, from: transcript.segments[index].start)
    isFollowing = true
    followLineHeard(animated: true)
  }

  /// Scroll to the line being heard, or to the first before any is, if the text is
  /// following and this Recording is the one that is playing or paused.
  private func followLineHeard(animated: Bool) {
    guard isFollowing, player.current == recording else { return }
    if LineTextView.isInFocus {
      // VoiceOver would lose its place in the text and go elsewhere. The button
      // is there for when the person is done with that line.
      isFollowing = false
      return
    }
    let line = player.index(heardIn: transcript.segments, of: recording) ?? 0
    withAnimation(animated && !reducesMotion && isNear(line) ? .default : nil) {
      position.scrollTo(id: line, anchor: followingAnchor)
    }
  }

  /// Whether the line at `index` is close enough to what is in view for the text to
  /// glide there. In hours of text, gliding past everything between takes seconds.
  private func isNear(_ index: Int) -> Bool {
    guard let shown = position.viewID(type: Int.self) else { return false }
    return abs(index - shown) <= 30
  }

  /// Scroll to the current Match, if there is one, and have VoiceOver read out
  /// where the search stands.
  private func showCurrentMatch(animated: Bool) {
    guard let search, let summary = search.summary else { return }
    var announcement = AttributedString(summary)
    if let segment = search.currentSegment {
      withAnimation(animated && isNear(segment) ? .default : nil) {
        position.scrollTo(id: segment, anchor: .center)
      }
      announcement += AttributedString(". \(transcript.segments[segment].text)")
    }
    // Behind the letters that VoiceOver reads out while the person types, and
    // otherwise ahead of what it says of a screen that has just opened.
    announcement.accessibilitySpeechAnnouncementPriority = isTyping ? .low : .high
    AccessibilityNotification.Announcement(announcement).post()
  }
}

/// Tell which line is heard, each time that changes.
///
/// It shows nothing, and is a view of its own because the place in a Recording
/// changes many times a second, and the lines must not be looked at each time.
private struct HeardLineReader: View {
  let player: Player
  let recording: PlayableRecording
  let segments: [Segment]

  /// Called with the line that is heard from now on, if any.
  let change: (Int?) -> Void

  var body: some View {
    Color.clear
      .onChange(of: player.index(heardIn: segments, of: recording)) { _, line in
        change(line)
      }
  }
}

/// Offer to copy a Transcript and to share it, as it is shown.
///
/// It is a view of its own because writing out hours of text takes a moment, and
/// the screen around it changes whenever the text scrolls.
private struct CopyAndShareButtons: View {
  let transcript: Transcript
  let includesTimestamps: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let shown = transcript.text(includingTimestamps: includesTimestamps)

    HStack(spacing: typeSize.isAccessibilitySize ? 8 : 24) {
      Button("Copy", systemImage: "document.on.document") {
        UIPasteboard.general.string = shown
      }
      ShareLink(item: shown)
    }
  }
}

extension TranscriptView where Actions == EmptyView {
  /// Show a Transcript with nothing to do but copy it, share it, and show or
  /// hide its timestamps.
  init(
    transcript: Transcript, player: Player, recording: PlayableRecording, file: URL,
    includesTimestamps: Bool, openingWords: String?,
    includeTimestamps: @escaping (Bool) -> Void
  ) {
    self.init(
      transcript: transcript, player: player, recording: recording, file: file,
      includesTimestamps: includesTimestamps, openingWords: openingWords,
      includeTimestamps: includeTimestamps
    ) {
      EmptyView()
    }
  }
}
