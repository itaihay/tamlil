/// Hold the search that is on in an open Transcript: what was typed, the
/// Matches, and which of them the person has got to.
public struct TranscriptSearch: Sendable {
  /// What a search does to one line: the parts to highlight, and which of
  /// them belongs to the current Match, if any.
  public struct Highlights: Equatable, Sendable {
    public var ranges: [Range<String.Index>] = []
    public var current: Int?

    /// Highlight nothing.
    public init() {}
  }

  /// What was typed. Changing it goes to the first Match.
  public var typed: String {
    didSet {
      if typed != oldValue {
        current = 0
        findMatches()
      }
    }
  }

  private var lines: [SpokenLine]
  private var text: SearchableTranscript
  private var isBlank = true
  private var matches: [Match] = []
  private var current = 0

  /// The parts to highlight in each line that has any, along with the place
  /// among `matches` of the Match each belongs to.
  private var parts: [Int: [(range: Range<String.Index>, match: Int)]] = [:]

  /// Start searching the `lines` of a Transcript for what was `typed`, which may
  /// be nothing yet.
  public init(_ lines: [SpokenLine], typed: String) {
    self.lines = lines
    text = SearchableTranscript(lines)
    self.typed = typed
    findMatches()
  }

  public var hasMatches: Bool { !matches.isEmpty }

  /// Where the current Match begins: in which line, and at which letter of it.
  public var currentStart: (line: Int, index: String.Index)? {
    guard hasMatches, let part = matches[current].parts.first else { return nil }
    return (part.segment, part.range.lowerBound)
  }

  /// Say which Match is the current one and how many there are, or that there
  /// are none, unless nothing has been typed.
  public var summary: String? {
    if isBlank { return nil }
    return hasMatches ? "\(current + 1) of \(matches.count)" : "No matches"
  }

  /// Go on by `steps` Matches, or back if that is negative, carrying on from the
  /// other end past the last or the first.
  public mutating func move(by steps: Int) {
    guard hasMatches else { return }
    current = (current + steps + matches.count) % matches.count
  }

  /// Search `lines` from now on, which are those of the same Transcript with its Speakers shown,
  /// hidden or named.
  ///
  /// The current Match stays the current one. The lines have the same words in the same order,
  /// and a Match may run from one into the next, so there are as many as before.
  public mutating func search(in lines: [SpokenLine]) {
    self.lines = lines
    text = SearchableTranscript(lines)
    findMatches()
    if current >= matches.count { current = 0 }
  }

  /// Return what to highlight in `line`, which is shown at `index`.
  ///
  /// It is nothing if other lines are searched, as for the moment before the search is told that
  /// they changed. What was found is not in this text then.
  public func highlights(in line: SpokenLine, at index: Int) -> Highlights {
    var highlights = Highlights()
    guard let parts = parts[index], lines[index].text == line.text else { return highlights }
    highlights.ranges = parts.map(\.range)
    highlights.current = parts.firstIndex { $0.match == current }
    return highlights
  }

  private mutating func findMatches() {
    let words = SearchWords(typed)
    isBlank = words == nil
    matches = words.map(text.matches) ?? []
    parts = [:]
    for (index, match) in matches.enumerated() {
      for part in match.parts { parts[part.segment, default: []].append((part.range, index)) }
    }
  }
}
