import SwiftUI
import TamlilCore

/// Hold the search that is on in an open Transcript: what was typed, the
/// Matches, and which of them the person has got to.
struct TranscriptSearch {
  /// What a search does to one Segment: the parts to highlight, and which of
  /// them belongs to the current Match, if any.
  struct Highlights: Equatable {
    var ranges: [Range<String.Index>] = []
    var current: Int?
  }

  /// What was typed. Changing it goes to the first Match.
  var typed: String {
    didSet {
      if typed != oldValue { findMatches() }
    }
  }

  private let transcript: SearchableTranscript
  private var isBlank = true
  private var matches: [Match] = []
  private var current = 0

  /// The parts to highlight in each Segment that has any, along with the place
  /// among `matches` of the Match each belongs to.
  private var parts: [Int: [(range: Range<String.Index>, match: Int)]] = [:]

  /// Start searching `transcript` for what was `typed`, which may be nothing
  /// yet.
  init(_ transcript: Transcript, typed: String) {
    self.transcript = SearchableTranscript(transcript)
    self.typed = typed
    findMatches()
  }

  var hasMatches: Bool { !matches.isEmpty }

  /// Where the current Match begins: in which Segment, and at which letter of it.
  var currentStart: (segment: Int, index: String.Index)? {
    guard hasMatches, let part = matches[current].parts.first else { return nil }
    return (part.segment, part.range.lowerBound)
  }

  /// Say which Match is the current one and how many there are, or that there
  /// are none, unless nothing has been typed.
  var summary: String? {
    if isBlank { return nil }
    return hasMatches ? "\(current + 1) of \(matches.count)" : "No matches"
  }

  /// Go on by `steps` Matches, or back if that is negative, carrying on from the
  /// other end past the last or the first.
  mutating func move(by steps: Int) {
    guard hasMatches else { return }
    current = (current + steps + matches.count) % matches.count
  }

  func highlights(in segment: Int) -> Highlights {
    guard let parts = parts[segment] else { return Highlights() }
    return Highlights(
      ranges: parts.map(\.range), current: parts.firstIndex { $0.match == current })
  }

  private mutating func findMatches() {
    let words = SearchWords(typed)
    isBlank = words == nil
    matches = words.map(transcript.matches) ?? []
    current = 0
    parts = [:]
    for (index, match) in matches.enumerated() {
      for part in match.parts { parts[part.segment, default: []].append((part.range, index)) }
    }
  }
}

/// Offer the field to type in, the count of Matches, and the ways to step
/// through them and to close the search, on glass at the bottom of the page.
///
/// It is not the system's search field, which has no room for a count and arrows, nor
/// is it in the system's bottom bar, which stays behind the keyboard.
struct TranscriptSearchBar: View {
  @Binding var search: TranscriptSearch

  /// Whether the person is typing in the field.
  let isTyping: FocusState<Bool>.Binding

  /// Called when the person asks for the next Match, with 1, or for the
  /// previous one, with -1.
  let move: (Int) -> Void

  let close: () -> Void

  @Environment(\.dynamicTypeSize) private var typeSize

  /// Whether the field has a line to itself. In larger text the count and the buttons
  /// would leave no room to type beside them.
  private var isStacked: Bool { typeSize >= .xLarge }

  var body: some View {
    // One layout or the other around the same field, which so keeps its focus.
    let layout =
      isStacked
      ? AnyLayout(VStackLayout(spacing: Theme.Distance.controls))
      : AnyLayout(HStackLayout(spacing: Theme.Distance.controls))
    layout {
      field
      HStack(spacing: Theme.Distance.controls) {
        if isStacked {
          if let summary = search.summary {
            count(summary)
              .minimumScaleFactor(0.5)
              .padding(.horizontal, Theme.Distance.chipInset)
              .frame(minHeight: Theme.Distance.bottomControl)
              .glassEffect(.regular, in: .capsule)
          }
          Spacer(minLength: 0)
        }
        HStack(spacing: 0) {
          button("Previous Match", symbol: "chevron.up") { move(-1) }
            .disabled(!search.hasMatches)
          button("Next Match", symbol: "chevron.down") { move(1) }
            .disabled(!search.hasMatches)
        }
        .glassEffect(.regular.interactive(), in: .capsule)
        button("Close Search", symbol: "xmark", action: close)
          .glassEffect(.regular.interactive(), in: .capsule)
      }
    }
    .padding(.horizontal, Theme.Distance.inset)
    .padding(.vertical, Theme.Distance.close)
    // The text would show in the gaps between two lines of glass, and be taken for part
    // of them.
    .background(isStacked ? Theme.paper : Color.clear)
  }

  /// What is typed, with the count at its end if there is room for both.
  private var field: some View {
    HStack(spacing: Theme.Distance.close) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(Theme.ink2)
        .accessibilityHidden(true)
      // The prompt is short enough for the field, and VoiceOver reads the title.
      TextField(
        "Search in Transcript", text: $search.typed,
        prompt: Text("Search").foregroundStyle(Theme.ink2)
      )
      .textFieldStyle(.plain)
      .foregroundStyle(Theme.ink)
      .autocorrectionDisabled()
      .submitLabel(.search)
      .focused(isTyping)
      .onAppear {
        // One that comes with its words is there to be read, not typed in.
        if search.typed.isEmpty { isTyping.wrappedValue = true }
      }
      if !isStacked, let summary = search.summary {
        count(summary)
          .fixedSize()
      }
    }
    .padding(.horizontal, Theme.Distance.chipInset)
    .padding(.vertical, Theme.Distance.chipPadding)
    .frame(minHeight: Theme.Distance.bottomControl)
    // All of it leads to the text, which is lower than the glass around it.
    .contentShape(.capsule)
    .onTapGesture { isTyping.wrappedValue = true }
    .glassEffect(.regular, in: .capsule)
  }

  private func count(_ summary: String) -> some View {
    Text(summary)
      .font(Theme.Style.count)
      .foregroundStyle(Theme.ink2)
      .lineLimit(1)
  }

  /// Make a button that is a symbol alone. Like those of the system's bars, it stops
  /// growing with the text and shows itself large when held instead.
  private func button(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .labelStyle(.iconOnly)
        .imageScale(.large)
        .frame(
          minWidth: Theme.Distance.bottomControl, minHeight: Theme.Distance.bottomControl
        )
        .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .accessibilityShowsLargeContentViewer()
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }
}
