import SwiftUI
import TamlilCore
import UIKit

/// Show a Transcript as a page to read, with or without timestamps, and the two ways of
/// taking it out of the app in the bar at the bottom, with room beside them for whatever
/// else can be done.
///
/// Copy and Share give the lines that are on screen, with or without timestamps and Speakers as
/// they are there, but with each time in brackets at the start of its line. Share can also give
/// them as a file, or below instructions for another app to summarize them. While a search is
/// on, its field and arrows are there instead of that bar.
///
/// Playing can start from any line. While the Recording is playing or paused, the
/// line being heard is marked, and while it plays the text follows it: it scrolls
/// to keep that line in view. Scrolling by hand, searching and selecting text end
/// that at once, and only the person's asking for it starts it again.
struct TranscriptView<Heading: View, UnderHeading: View, Actions: View>: View {
  /// The name of the Recording, for the bar once the heading is scrolled away.
  let name: String

  /// What the bar says until then, if anything.
  var pageTitle = ""

  /// What goes below the name in the bar, if anything has to stay in sight.
  var subtitle = ""

  /// The lines of the Transcript, with their Speakers if those are to be shown.
  let lines: [SpokenLine]

  let player: Player

  /// The Recording it was made from, and where the audio of that is.
  let recording: PlayableRecording
  let file: URL

  let includesTimestamps: Bool

  /// Whether the `lines` have their Speakers, or `nil` if those are not known and there is
  /// nothing to show or hide.
  let includesSpeakers: Bool?

  /// Which models told the Speakers apart, if they are shown.
  let speakerCredit: String?

  /// The words to search for from the start, if the person came here from a
  /// search that found them in this Transcript.
  var openingWords: String?

  /// Whether to open it at its top otherwise, even while the Recording is playing and it
  /// would open at the line being heard.
  var opensAtTop = false

  /// Called when the person shows or hides the timestamps, with whether they
  /// are to be included from then on.
  let includeTimestamps: (Bool) -> Void

  /// The same for the Speakers.
  let includeSpeakers: (Bool) -> Void

  /// Called when the person asks to name the Speakers, or `nil` if there are none.
  let nameSpeakers: (() -> Void)?

  /// Whether there is anything among the `actions`. Copy and Share are symbols alone then.
  let hasActions: Bool

  /// What the page begins with, most often a `RecordingHeading`.
  @ViewBuilder let heading: Heading

  /// What else concerns the whole Recording, below its player, or nothing.
  @ViewBuilder let underHeading: UnderHeading

  /// What else can be done with it, before Copy and Share, if `hasActions`. It is offered
  /// even when no speech was found and there is no text to take.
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

  @Environment(TextSizeSetting.self) private var textSize: TextSizeSetting?
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reducesMotion

  /// Whether the text is set so large that a line may be taller than the page.
  private var isLarge: Bool {
    typeSize.isAccessibilitySize || (textSize?.size.scale ?? 1) > 1
  }

  /// Where in the view the line being heard is put: near the top, to leave the lines
  /// that come next in view. Very large text starts at the very top, because one
  /// line may be taller than the view.
  private var followingAnchor: UnitPoint { isLarge ? .top : UnitPoint(x: 0.5, y: 0.25) }

  var body: some View {
    if lines.isEmpty {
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
        // Only a finger does this. What scrolls to a line is in another phase.
        .onScrollPhaseChange { _, phase in
          if phase == .interacting { isFollowing = false }
        }
        .background {
          HeardLineReader(player: player, recording: recording, lines: lines) {
            heard.index = $0
            followLineHeard()
          }
        }
        // Not in the system's bar: only what is in the safe area moves up with the
        // keyboard. The text also scrolls clear of it, as it does of the bar.
        .safeAreaInset(edge: .bottom, spacing: 0) { searchBar }
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            Button("Search", systemImage: "magnifyingglass") {
              if search == nil {
                search = TranscriptSearch(lines, typed: "")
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
        .onAppear(perform: open)
        .onChange(of: lines) { old, _ in keepPlace(from: old) }
        .onChange(of: search?.typed) { old, new in
          // Only for what is typed here, and not when the search opens or closes.
          guard old != nil, new != nil else { return }
          isFollowing = false
          showCurrentMatch(animated: false)
        }
        .onChange(of: player.isPlaying(recording)) { _, isPlaying in
          guard isPlaying else { return }
          // It is at the button that was just pressed, which would be scrolled away.
          if LineTextView.isReadByAssistant { isFollowing = false }
          followLineHeard()
        }
    }
  }

  /// Lay out `content` below the heading.
  private func page(@ViewBuilder content: () -> some View) -> some View {
    ReadingPage(
      name: name, pageTitle: pageTitle, subtitle: subtitle,
      player: PlayerView(player: player, recording: recording, file: file),
      followAlong: offersToFollow ? { follow() } : nil,
      leaveText: { isFollowing = false }, position: $position
    ) {
      heading
    } underHeading: {
      underHeading
    } content: {
      content()
    }
  }

  /// The Transcript, one paragraph per line, and below it who told its Speakers apart.
  @ViewBuilder private var paragraphs: some View {
    ForEach(lines.indices, id: \.self) { index in
      TranscriptLine(
        line: lines[index], index: index, includesTimestamp: includesTimestamps,
        latestTime: lines.last?.startText,
        highlights: search?.highlights(in: lines[index], at: index)
          ?? TranscriptSearch.Highlights(),
        heard: heard
      ) {
        play(from: index)
      } select: {
        // The text must not move away from under the finger.
        isFollowing = false
      }
    }
    if let speakerCredit {
      Text(speakerCredit)
        .font(Theme.Style.small)
        .foregroundStyle(Theme.ink3)
        .padding(.top, Theme.Distance.close)
    }
  }

  /// Decide what is shown first, or what is on coming back from a screen that was opened
  /// above this one.
  private func open() {
    heard.index = player.index(heardIn: lines, of: recording)
    let isPlaying = player.isPlaying(recording)
    guard !hasOpened else {
      if search == nil, isPlaying { showLineHeard() }
      return
    }
    hasOpened = true
    if let openingWords {
      isFollowing = false
      search = TranscriptSearch(lines, typed: openingWords)
      showCurrentMatch(animated: false)
    } else if isPlaying {
      // The first is for the page not to scroll by itself. Follow Along is there for that.
      if opensAtTop { isFollowing = false } else { showLineHeard() }
    }
  }

  /// Stay at the same words now that the lines are others than the `old` ones, because the
  /// Speakers were detected, or shown or hidden.
  private func keepPlace(from old: [SpokenLine]) {
    let place = position.viewID(type: Int.self)
    // Asked first, while the search still goes by the old lines.
    let isAtMatch = place != nil && place == search?.currentStart?.line
    search?.search(in: lines)
    heard.index = player.index(heardIn: lines, of: recording)

    if isFollowing, player.isPlaying(recording) {
      followLineHeard(animated: false)
    } else if isAtMatch, let start = search?.currentStart {
      let text = lines[start.line].text
      position.scrollTo(id: start.line, anchor: anchor(for: start.index, in: text))
    } else if let place, old.indices.contains(place),
      let line = lines.index(showing: old[place])
    {
      // Without one, the page is at its heading and stays there.
      position.scrollTo(id: line, anchor: .top)
    }
  }

  // MARK: - Following what is heard

  /// Whether to offer Follow Along, which is while the text could follow and does not.
  private var offersToFollow: Bool {
    !lines.isEmpty && !isFollowing && player.isPlaying(recording)
  }

  /// Play from the start of the line at `index`, whatever is playing now, and
  /// follow from there.
  private func play(from index: Int) {
    player.play(recording, in: file, from: lines[index].start)
    follow()
  }

  /// Go to the line being heard and follow from there.
  private func follow() {
    isFollowing = true
    followLineHeard()
  }

  /// Open the page at the line being heard, and follow from there.
  private func showLineHeard() {
    isFollowing = true
    followLineHeard(animated: false)
    // VoiceOver may be anywhere on the page, and would lose its place at the next line.
    if LineTextView.isReadByAssistant { isFollowing = false }
  }

  /// Scroll to the line being heard, or to the first before any is, if the text is
  /// following and this Recording is the one that is playing or paused.
  private func followLineHeard(animated: Bool = true) {
    guard isFollowing, player.current == recording else { return }
    if LineTextView.isInFocus {
      // VoiceOver would lose its place in the text and go elsewhere. The button
      // is there for when the person is done with that line.
      isFollowing = false
      return
    }
    let line = player.index(heardIn: lines, of: recording) ?? 0
    withAnimation(animated && !reducesMotion && isNear(line) ? .default : nil) {
      if line == 0, !isLarge {
        // Together with the heading and the player, which are right above it.
        position.scrollTo(edge: .top)
      } else {
        position.scrollTo(id: line, anchor: followingAnchor)
      }
    }
  }

  /// Whether the line at `index` is close enough to what is in view for the text to
  /// glide there. In hours of text, gliding past everything between takes seconds.
  private func isNear(_ index: Int) -> Bool {
    // Above the first line there is none to go by.
    let start = position.edge == .bottom ? lines.count - 1 : 0
    return abs(index - (position.viewID(type: Int.self) ?? start)) <= 30
  }

  // MARK: - The search and the bar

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
        isFollowing = false
        search?.move(by: steps)
        showCurrentMatch(animated: true)
      } close: {
        isTyping = false
        search = nil
      }
    }
  }

  /// What the bar offers, in words too where there is room.
  @ViewBuilder private var barButtons: some View {
    actions
    CopyButton(lines: lines, includesTimestamps: includesTimestamps, hasWords: !hasActions)
    ShareButton(
      name: name, lines: lines, includesTimestamps: includesTimestamps, hasWords: !hasActions)
    textOptions
  }

  /// Offer how the text is shown: the timestamps and the Speakers of this Transcript, and the
  /// size of every Transcript.
  private var textOptions: some View {
    Menu {
      Toggle(
        "Timestamps",
        isOn: Binding {
          includesTimestamps
        } set: {
          includeTimestamps($0)
        })
      if let includesSpeakers {
        Toggle(
          "Speakers",
          isOn: Binding {
            includesSpeakers
          } set: {
            includeSpeakers($0)
          })
      }
      if let nameSpeakers {
        // The button for it is at the top of the page, which may be hours of text away.
        Button("Name Speakers…", systemImage: "person.2", action: nameSpeakers)
          // Unlike the rest it opens something, which the menu would be in front of.
          .menuActionDismissBehavior(.enabled)
      }
      if let textSize {
        // A list of the sizes and not a smaller and a larger A, so that the one that is
        // on is seen, and heard. Not a `Picker`, which leaves out what the list is of.
        Section("Text Size") {
          ForEach(TextSize.allCases, id: \.self) { size in
            Toggle(
              size.label,
              isOn: Binding {
                textSize.size == size
              } set: { _ in
                textSize.size = size
              })
          }
        }
      }
    } label: {
      Label("Text Options", systemImage: "textformat.size")
        .labelStyle(.iconOnly)
    }
    // From the top down although it opens upwards, or the sizes would run backwards.
    .menuOrder(.fixed)
    // It stays open, for the person to see what each choice does to the text behind it.
    .menuActionDismissBehavior(.disabled)
  }

  /// Scroll to the current Match, if there is one, and have VoiceOver read out
  /// where the search stands.
  private func showCurrentMatch(animated: Bool) {
    guard let search, let summary = search.summary else { return }
    var announcement = AttributedString(summary)
    if let start = search.currentStart {
      let text = lines[start.line].text
      let glides = animated && !reducesMotion && isNear(start.line)
      withAnimation(glides ? .default : nil) {
        position.scrollTo(id: start.line, anchor: anchor(for: start.index, in: text))
      }
      announcement += AttributedString(". \(text)")
    }
    // Behind the letters that VoiceOver reads out while the person types, and
    // otherwise ahead of what it says of a screen that has just opened.
    announcement.accessibilitySpeechAnnouncementPriority = isTyping ? .low : .high
    AccessibilityNotification.Announcement(announcement).post()
  }

  /// Return which point of a line with this `text` to bring to the same point of the
  /// page, for the Match that begins at `index` to be in view.
  ///
  /// That is the middle, unless the text is set so large that a Segment may be taller
  /// than the page and its middle far from the Match. Then it is as far down as the Match
  /// is in the text, which is in view however tall the Segment is.
  private func anchor(for index: String.Index, in text: String) -> UnitPoint {
    guard isLarge, !text.isEmpty else { return .center }
    let before = text.distance(from: text.startIndex, to: index)
    return UnitPoint(x: 0.5, y: Double(before) / Double(text.count))
  }
}

/// Copy the text of a Transcript as it is on screen.
///
/// This and `ShareButton` are views of their own, given no more than they need, because the
/// page is looked at again with every line that is heard and every Match. In there, the text
/// of a Recording of hours would be written out anew each time.
private struct CopyButton: View {
  let lines: [SpokenLine]
  let includesTimestamps: Bool

  /// Whether there is room for its name beside its symbol.
  let hasWords: Bool

  var body: some View {
    Button {
      UIPasteboard.general.string = lines.text(includingTimestamps: includesTimestamps)
      // Nothing else tells VoiceOver that it was done.
      AccessibilityNotification.Announcement("Copied").post()
    } label: {
      TakeOutLabel(title: "Copy", symbol: "document.on.document", hasWords: hasWords)
    }
  }
}

/// Share the text of a Transcript as it is on screen: alone, as a file, or with what another app
/// needs to know to summarize it. The person then picks the app, and only that app receives it.
private struct ShareButton: View {
  /// The name of the Recording, which the file gets.
  let name: String

  let lines: [SpokenLine]
  let includesTimestamps: Bool

  /// Whether there is room for its name beside its symbol.
  let hasWords: Bool

  /// What the share sheet shows beside the name of the file, which is an empty grid otherwise.
  /// It is drawn here, because of a system symbol the share sheet shows only a white square.
  private static let fileIcon = {
    let size = CGSize(width: 120, height: 120)
    return UIGraphicsImageRenderer(size: size).image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: size))
      let symbol = UIImage(
        systemName: "text.document", withConfiguration: UIImage.SymbolConfiguration(pointSize: 64)
      )?.withTintColor(.darkGray, renderingMode: .alwaysOriginal)
      guard let symbol else { return }
      symbol.draw(
        at: CGPoint(
          x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2))
    }
  }()

  var body: some View {
    let text = lines.text(includingTimestamps: includesTimestamps)
    let file = TranscriptFile(recordingName: name, text: text)
    Menu {
      ShareLink(item: text) {
        Label("Text", systemImage: "text.alignleft")
      }
      ShareLink(
        item: file,
        preview: SharePreview(file.name, icon: Image(uiImage: Self.fileIcon))
      ) {
        Label("TXT File", systemImage: "text.document")
      }
      ShareLink(
        item: lines.textWithSummaryInstructions(includingTimestamps: includesTimestamps)
      ) {
        Text("Text with Summary Instructions")
        Text("For Claude, ChatGPT and other apps")
        Image(systemName: "list.bullet.clipboard")
      }
    } label: {
      TakeOutLabel(title: "Share", symbol: "square.and.arrow.up", hasWords: hasWords)
    }
    // From the top down although it opens upwards, as Text Options does.
    .menuOrder(.fixed)
  }
}

/// Name one of the two.
private struct TakeOutLabel: View {
  let title: String
  let symbol: String
  let hasWords: Bool

  var body: some View {
    if hasWords {
      BarButtonLabel(title: title, symbol: symbol)
    } else {
      Label(title, systemImage: symbol)
        .labelStyle(.iconOnly)
    }
  }
}

/// Tell which line is heard, each time that changes.
///
/// It shows nothing, and is a view of its own because the place in a Recording
/// changes many times a second, and the lines must not be looked at each time.
private struct HeardLineReader: View {
  let player: Player
  let recording: PlayableRecording
  let lines: [SpokenLine]

  /// Called with the line that is heard from now on, if any.
  let change: (Int?) -> Void

  var body: some View {
    Color.clear
      .onChange(of: player.index(heardIn: lines, of: recording)) { _, line in
        change(line)
      }
  }
}
