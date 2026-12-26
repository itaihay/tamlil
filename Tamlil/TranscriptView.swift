import SwiftUI
import TamlilCore
import UIKit

/// Show a Transcript as a page to read, with or without timestamps, and the two ways of
/// taking it out of the app in the bar at the bottom, with room beside them for whatever
/// else can be done.
///
/// Copy and Share give the lines that are on screen, with or without timestamps as they
/// are there, but with each time in brackets at the start of its line. While a search is on,
/// its field and arrows are there instead of that bar.
struct TranscriptView<Heading: View, Actions: View>: View {
  /// The name of the Recording, for the bar once the heading is scrolled away.
  let name: String

  /// What the bar says until then, if anything.
  var pageTitle = ""

  /// What goes below the name in the bar, if anything has to stay in sight.
  var subtitle = ""

  let transcript: Transcript
  let includesTimestamps: Bool

  /// The words to search for from the start, if the person came here from a
  /// search that found them in this Transcript.
  var openingWords: String?

  /// Where to open it otherwise, which is the top unless the person was reading its text
  /// while it was being recognized.
  var openingPlace = ReadingPlace()

  /// Called when the person shows or hides the timestamps, with whether they
  /// are to be included from then on.
  let includeTimestamps: (Bool) -> Void

  /// What the page begins with, most often a `RecordingHeading`.
  @ViewBuilder let heading: Heading

  /// What else can be done with it, before Copy and Share, which are symbols alone if
  /// there is anything. It is offered even when no speech was found and there is no text
  /// to take.
  @ViewBuilder let actions: Actions

  /// The search that is on, if any.
  @State private var search: TranscriptSearch?

  /// Whether the search for `openingWords` was started, which happens once.
  @State private var hasOpened = false

  @State private var position = ScrollPosition(idType: Int.self)

  @FocusState private var isTyping: Bool

  @Environment(TextSizeSetting.self) private var textSize: TextSizeSetting?
  @Environment(\.dynamicTypeSize) private var typeSize

  private var hasActions: Bool { Actions.self != EmptyView.self }

  var body: some View {
    if transcript.segments.isEmpty {
      page {
        EmptyPage(
          title: "No speech found", symbol: "waveform.slash",
          advice: "Tamlil heard no words in this recording.")
      }
      .toolbar {
        if hasActions {
          ToolbarSpacer(.flexible, placement: .bottomBar)
          ToolbarItemGroup(placement: .bottomBar) { actions }
          ToolbarSpacer(.flexible, placement: .bottomBar)
        }
      }
    } else {
      page { paragraphs }
        .scrollDismissesKeyboard(.immediately)
        // Not in the system's bar: only what is in the safe area moves up with the
        // keyboard. The text also scrolls clear of it, as it does of the bar.
        .safeAreaInset(edge: .bottom, spacing: 0) { searchBar }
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
        .toolbar {
          // The search takes its place while it is on.
          if search == nil {
            // One on each side, for the bar to stand in the middle.
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItemGroup(placement: .bottomBar) { barButtons }
            ToolbarSpacer(.flexible, placement: .bottomBar)
          }
        }
        .onAppear {
          guard !hasOpened else { return }
          hasOpened = true
          guard let openingWords else {
            openingPlace.show(in: &position)
            return
          }
          search = TranscriptSearch(transcript, typed: openingWords)
          showCurrentMatch(animated: false)
        }
        .onChange(of: search?.typed) { old, new in
          // Only for what is typed here, and not when the search opens or closes.
          if old != nil, new != nil { showCurrentMatch(animated: false) }
        }
    }
  }

  /// Lay out `content` below the heading.
  private func page(@ViewBuilder content: () -> some View) -> some View {
    ReadingPage(name: name, pageTitle: pageTitle, subtitle: subtitle, position: $position) {
      heading
    } underHeading: {
      // MARK: The player goes here (#105)
      EmptyView()
    } content: {
      content()
    }
  }

  /// The Transcript, one paragraph per Segment.
  private var paragraphs: some View {
    ForEach(transcript.segments.indices, id: \.self) { index in
      let segment = transcript.segments[index]
      SegmentParagraph(
        text: text(of: index), time: includesTimestamps ? segment.startText : nil,
        latestTime: transcript.segments.last?.startText
      )
      .textSelection(.enabled)
    }
  }

  /// Write out the Segment at `index`, with any Matches in it highlighted.
  private func text(of index: Int) -> AttributedString {
    let highlights = search?.highlights(in: index) ?? TranscriptSearch.Highlights()
    return AttributedString(
      transcript.segments[index].text, highlighting: highlights.ranges,
      current: highlights.current)
  }

  /// The field of the search that is on, at the bottom of the page.
  @ViewBuilder private var searchBar: some View {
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
        isTyping = false
        search = nil
      }
      .padding(.horizontal, Theme.Distance.inset)
      .padding(.vertical, Theme.Distance.close)
    }
  }

  /// What the bar offers. In words too where there is room, which a bar leaves out unless
  /// it is told.
  @ViewBuilder private var barButtons: some View {
    actions
    if hasActions {
      copyButton
        .labelStyle(.iconOnly)
      shareButton
        .labelStyle(.iconOnly)
    } else {
      copyButton
        .labelStyle(.titleAndIcon)
      shareButton
        .labelStyle(.titleAndIcon)
    }
    textOptions
  }

  private var copyButton: some View {
    Button("Copy", systemImage: "document.on.document") {
      UIPasteboard.general.string = transcript.text(includingTimestamps: includesTimestamps)
    }
  }

  private var shareButton: some View {
    ShareLink(item: transcript.text(includingTimestamps: includesTimestamps)) {
      Label("Share", systemImage: "square.and.arrow.up")
    }
  }

  /// Offer how the text is shown: the timestamps of this Transcript, and the size of
  /// every Transcript.
  private var textOptions: some View {
    Menu {
      Toggle(
        "Timestamps",
        isOn: Binding {
          includesTimestamps
        } set: {
          includeTimestamps($0)
        })
      if let textSize {
        // A list of the sizes and not a smaller and a larger A, so that the one that is
        // on is seen, and heard.
        Section("Text Size") {
          Picker("Text Size", selection: Bindable(textSize).size) {
            ForEach(TextSize.allCases, id: \.self) { size in
              Text(size.label)
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
        }
      }
    } label: {
      Label("Text Options", systemImage: "textformat.size")
        .labelStyle(.iconOnly)
    }
    // It stays open, for the person to see what each choice does to the text behind it.
    .menuActionDismissBehavior(.disabled)
  }

  /// Scroll to the current Match, if there is one, and have VoiceOver read out
  /// where the search stands.
  private func showCurrentMatch(animated: Bool) {
    guard let search, let summary = search.summary else { return }
    var announcement = AttributedString(summary)
    if let start = search.currentStart {
      let text = transcript.segments[start.segment].text
      withAnimation(animated ? .default : nil) {
        position.scrollTo(id: start.segment, anchor: anchor(for: start.index, in: text))
      }
      announcement += AttributedString(". \(text)")
    }
    // Behind the letters that VoiceOver reads out while the person types, and
    // otherwise ahead of what it says of a screen that has just opened.
    announcement.accessibilitySpeechAnnouncementPriority = isTyping ? .low : .high
    AccessibilityNotification.Announcement(announcement).post()
  }

  /// Return which point of a Segment with this `text` to bring to the same point of the
  /// page, for the Match that begins at `index` to be in view.
  ///
  /// That is the middle, unless the text is set so large that a Segment may be taller
  /// than the page and its middle far from the Match. Then it is as far down as the Match
  /// is in the text, which is in view however tall the Segment is.
  private func anchor(for index: String.Index, in text: String) -> UnitPoint {
    let isLarge = typeSize.isAccessibilitySize || (textSize?.size.scale ?? 1) > 1
    guard isLarge, !text.isEmpty else { return .center }
    let before = text.distance(from: text.startIndex, to: index)
    return UnitPoint(x: 0.5, y: Double(before) / Double(text.count))
  }
}

extension TranscriptView where Actions == EmptyView {
  /// Show a Transcript with nothing to do but copy it, share it, and choose how its text
  /// is shown.
  init(
    name: String, transcript: Transcript, includesTimestamps: Bool, openingWords: String?,
    openingPlace: ReadingPlace, includeTimestamps: @escaping (Bool) -> Void,
    @ViewBuilder heading: () -> Heading
  ) {
    self.init(
      name: name, transcript: transcript, includesTimestamps: includesTimestamps,
      openingWords: openingWords, openingPlace: openingPlace,
      includeTimestamps: includeTimestamps, heading: heading
    ) {
      EmptyView()
    }
  }
}
