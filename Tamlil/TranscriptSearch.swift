import SwiftUI
import TamlilCore

/// Hold the search that is on in an open Transcript: what was typed, the
/// Matches, and which of them the person has got to.
struct TranscriptSearch {
  /// What a search does to one Segment: the parts to highlight, and which of
  /// them belongs to the current Match, if any.
  struct Highlights {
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

  /// The Segment in which the current Match begins.
  var currentSegment: Int? { hasMatches ? matches[current].parts.first?.segment : nil }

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
/// through them and to close the search.
struct TranscriptSearchBar: View {
  @Binding var search: TranscriptSearch

  /// Whether the person is typing in the field.
  let isTyping: FocusState<Bool>.Binding

  /// Called when the person asks for the next Match, with 1, or for the
  /// previous one, with -1.
  let move: (Int) -> Void

  let close: () -> Void

  var body: some View {
    HStack(spacing: Theme.Distance.besideText) {
      TextField(
        "Search in Transcript", text: $search.typed,
        prompt: Text("Search in Transcript").foregroundStyle(Theme.ink2)
      )
      .autocorrectionDisabled()
      .submitLabel(.search)
      .focused(isTyping)
      .onAppear {
        // One that comes with its words is there to be read, not typed in.
        if search.typed.isEmpty { isTyping.wrappedValue = true }
      }
      .fieldShape()
      if let summary = search.summary {
        Text(summary)
          .font(Theme.Style.count)
          .foregroundStyle(Theme.ink2)
          .fixedSize()
      }
      Group {
        Button("Previous Match", systemImage: "chevron.up") { move(-1) }
          .disabled(!search.hasMatches)
        Button("Next Match", systemImage: "chevron.down") { move(1) }
          .disabled(!search.hasMatches)
        Button("Close Search", systemImage: "xmark", action: close)
      }
      .labelStyle(.iconOnly)
      .imageScale(.large)
    }
    .buttonStyle(.borderless)
  }
}
