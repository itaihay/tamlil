import SwiftUI
import TamlilCore
import UIKit

/// Show a Transcript, with or without timestamps, and the two ways of taking
/// it out of the app, with room beside them for whatever else can be done.
///
/// Copy and Share give the lines that are on screen, with or without timestamps
/// as they are there, but without the highlights of a search.
struct TranscriptView<Actions: View>: View {
  let transcript: Transcript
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

  /// Whether the search for `openingWords` was started, which happens once.
  @State private var hasOpened = false

  @State private var position = ScrollPosition(idType: Int.self)

  @FocusState private var isTyping: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    if transcript.segments.isEmpty {
      VStack(spacing: 16) {
        Text("No speech found.")
        actions
          .buttonStyle(.bordered)
      }
    } else {
      let shown = transcript.text(includingTimestamps: includesTimestamps)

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
            HStack(spacing: typeSize.isAccessibilitySize ? 8 : 24) {
              Button("Copy", systemImage: "document.on.document") {
                UIPasteboard.general.string = shown
              }
              ShareLink(item: shown)
            }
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
        guard !hasOpened else { return }
        hasOpened = true
        guard let openingWords else { return }
        search = TranscriptSearch(transcript, typed: openingWords)
        showCurrentMatch(animated: false)
      }
      .onChange(of: search?.typed) { old, new in
        // Only for what is typed here, and not when the search opens or closes.
        if old != nil, new != nil { showCurrentMatch(animated: false) }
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
          Text(line(index))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .scrollTargetLayout()
      .textSelection(.enabled)
    }
    .scrollPosition($position)
    .scrollDismissesKeyboard(.immediately)
    // The text is Hebrew, so it starts at the right edge whatever the
    // language of the interface around it.
    .environment(\.layoutDirection, .rightToLeft)
  }

  /// Write out the line of the Segment at `index`, with any Matches in it
  /// highlighted.
  private func line(_ index: Int) -> AttributedString {
    let segment = transcript.segments[index]
    let highlights = search?.highlights(in: index) ?? TranscriptSearch.Highlights()
    return AttributedString(segment.prefix(includingTimestamp: includesTimestamps))
      + AttributedString(
        segment.text, highlighting: highlights.ranges, current: highlights.current)
  }

  /// Scroll to the current Match, if there is one, and have VoiceOver read out
  /// where the search stands.
  private func showCurrentMatch(animated: Bool) {
    guard let search, let summary = search.summary else { return }
    var announcement = AttributedString(summary)
    if let segment = search.currentSegment {
      withAnimation(animated ? .default : nil) {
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

extension TranscriptView where Actions == EmptyView {
  /// Show a Transcript with nothing to do but copy it, share it, and show or
  /// hide its timestamps.
  init(
    transcript: Transcript, includesTimestamps: Bool, openingWords: String?,
    includeTimestamps: @escaping (Bool) -> Void
  ) {
    self.init(
      transcript: transcript, includesTimestamps: includesTimestamps, openingWords: openingWords,
      includeTimestamps: includeTimestamps
    ) {
      EmptyView()
    }
  }
}
