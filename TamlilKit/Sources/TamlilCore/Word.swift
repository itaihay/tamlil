import Foundation

/// Hold one word of a Segment, with the time at which it was recognized.
public struct Word: Equatable, Sendable {
  /// Seconds from the start of the Recording.
  public let start: TimeInterval

  /// The word as it stands in the Segment's text, with its punctuation and any
  /// space before it, so that the words of a Segment, put together, are exactly
  /// its text.
  public let text: String

  /// Describe `text` as recognized at `start`.
  public init(start: TimeInterval, text: String) {
    self.start = start
    self.text = text
  }
}

extension Word {
  /// What separates words, which is also what a Segment's text is trimmed of.
  static let spaces = CharacterSet.whitespacesAndNewlines

  /// Divide `text`, which has no space at either end, into its words, each with
  /// the time of the first of the `tokens` that it is made of.
  ///
  /// `tokenTimes` holds the time of each token, counted from `offset`. Tokens
  /// are parts of words, and a space in one, or alone in one, begins the next
  /// word. A dash or other punctuation that stands alone goes with the word
  /// before it, or with the first word if there is none before.
  ///
  /// The result is `nil` when the tokens have other words than the text, since
  /// their times would then be given to the wrong ones.
  static func words(
    of text: String, tokens: [String], tokenTimes: [TimeInterval], offset: TimeInterval
  ) -> [Word]? {
    let pieces = pieces(of: text)
    let starts = wordStarts(in: tokens, times: tokenTimes)
    guard tokens.count == tokenTimes.count, pieces.count == starts.count else { return nil }

    var words: [Word] = []
    for (piece, start) in zip(pieces, starts) {
      if let last = words.last, !isSpoken(piece) || !isSpoken(last.text) {
        words[words.count - 1] = Word(start: last.start, text: last.text + piece)
      } else {
        words.append(Word(start: offset + start, text: piece))
      }
    }
    return words
  }

  /// Cut `text` before every run of spaces.
  private static func pieces(of text: String) -> [String] {
    var pieces: [String.UnicodeScalarView] = []
    var isInWord = false
    for scalar in text.unicodeScalars {
      let isSpace = spaces.contains(scalar)
      if pieces.isEmpty || (isSpace && isInWord) { pieces.append(.init()) }
      pieces[pieces.count - 1].append(scalar)
      isInWord = !isSpace
    }
    return pieces.map { String($0) }
  }

  /// Return the time of each token in which a word begins. It is told by the
  /// spaces alone, because the engine writes a letter that is split between
  /// tokens differently in the tokens and in the text.
  private static func wordStarts(in tokens: [String], times: [TimeInterval]) -> [TimeInterval] {
    var starts: [TimeInterval] = []
    var isInWord = false
    for (token, time) in zip(tokens, times) {
      for scalar in token.unicodeScalars {
        let isSpace = spaces.contains(scalar)
        if !isSpace, !isInWord { starts.append(time) }
        isInWord = !isSpace
      }
    }
    return starts
  }

  /// Whether `text` has anything in it that is said, and not only punctuation.
  private static func isSpoken(_ text: String) -> Bool {
    text.unicodeScalars.contains { !spaces.contains($0) && !$0.properties.isPunctuation }
  }
}

extension Unicode.Scalar.Properties {
  /// Whether this is punctuation of any kind, dashes and quotation marks
  /// included.
  fileprivate var isPunctuation: Bool {
    switch generalCategory {
    case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
      .initialPunctuation, .finalPunctuation, .otherPunctuation:
      true
    default: false
    }
  }
}
