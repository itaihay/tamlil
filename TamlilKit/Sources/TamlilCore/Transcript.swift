import Foundation

/// Hold one span of speech in a Recording, with the text spoken in it.
///
/// Times are seconds from the start of the Recording.
public struct Segment: Equatable, Sendable {
  public let start: TimeInterval
  public let end: TimeInterval
  public let text: String

  /// The words of `text` in order, which put together are exactly the text, or
  /// `nil` when their times are not known, as in a Transcript saved before Tamlil
  /// kept them.
  public let words: [Word]?

  /// Describe the speech between `start` and `end` as `text`, made of `words` if
  /// their times are known.
  public init(start: TimeInterval, end: TimeInterval, text: String, words: [Word]? = nil) {
    self.start = start
    self.end = end
    self.text = text
    self.words = words
  }

  /// Assemble the Segment for the speech a recognizer heard between two
  /// pauses, so that every recognizer places its Segments the same way.
  ///
  /// `tokens` holds the parts of words that the text was put together from, with
  /// the spaces between words, and `tokenTimes` the time of each, counted from
  /// `offset`, which is where in the Recording the recognizer last started
  /// over. The result is `nil` when nothing was said.
  public init?(
    text: String, tokens: [String], tokenTimes: [TimeInterval], offset: TimeInterval
  ) {
    let text = text.trimmingCharacters(in: Word.spaces)
    guard !text.isEmpty else { return nil }
    self.init(
      start: offset + (tokenTimes.first ?? 0), end: offset + (tokenTimes.last ?? 0), text: text,
      words: Word.words(of: text, tokens: tokens, tokenTimes: tokenTimes, offset: offset))
  }

  /// Return the same Segment with no time in it later than `limit`.
  func ending(by limit: TimeInterval) -> Segment {
    Segment(
      start: min(start, limit), end: min(end, limit), text: text,
      words: words?.map { Word(start: min($0.start, limit), text: $0.text) })
  }

  /// Write the Segment out as its line of a Transcript, prefixed with its
  /// start time when `includingTimestamp` is set.
  public func line(includingTimestamp: Bool) -> String {
    prefix(includingTimestamp: includingTimestamp) + text
  }

  /// Return what comes before the text in that line, which is nothing without
  /// the timestamp.
  public func prefix(includingTimestamp: Bool) -> String {
    includingTimestamp ? "[\(startText)] " : ""
  }

  /// When the Segment starts, as minutes and seconds, led by hours once there are
  /// any. It is what stands beside the text on screen, without the brackets.
  public var startText: String { Self.timestamp(start) }

  /// Write `time` as minutes and seconds, led by hours once there are any.
  public static func timestamp(_ time: TimeInterval) -> String {
    let seconds = Int(time)
    let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60)
      : String(format: "%d:%02d", minutes, seconds % 60)
  }
}

/// Hold the text of one Recording, as its Segments in the order spoken.
public struct Transcript: Equatable, Sendable {
  public let segments: [Segment]

  /// Whether the time of every word is known, which Speaker Detection needs.
  ///
  /// It is not in a Transcript saved before Tamlil kept those times, unless
  /// there was no speech in the Recording and so no word to time.
  public var hasWordTimes: Bool { segments.allSatisfy { $0.words != nil } }

  /// Wrap Segments that are already in the order spoken.
  public init(segments: [Segment]) {
    self.segments = segments
  }

  /// The words it begins with, without a line break or a timestamp, or nothing if there
  /// was no speech.
  ///
  /// The first Segment alone may be a single word, so those after it are taken too,
  /// up to about twice what a phone shows on a line.
  var openingLine: String {
    let limit = 120
    var line = ""
    for segment in segments {
      for word in segment.text.split(whereSeparator: \.isWhitespace) {
        if line.isEmpty {
          line = String(word.prefix(limit))
        } else if line.count + 1 + word.count <= limit {
          line += " \(word)"
        } else {
          return line
        }
      }
    }
    return line
  }

  /// Write the Transcript out with one Segment per line, each prefixed
  /// with its start time when `includingTimestamps` is set.
  public func text(includingTimestamps: Bool) -> String {
    segments.map { $0.line(includingTimestamp: includingTimestamps) }.joined(separator: "\n")
  }

  /// Write the Transcript out in the same way below the instructions for a Summary, for
  /// another app to write one.
  public func textWithSummaryInstructions(includingTimestamps: Bool) -> String {
    let template = SummaryTemplate.forOtherApps
    // The timestamps are not words, and would make the Summary longer.
    let wordLimit = template.length.limit(for: text(includingTimestamps: false))
    return template.prompt(
      for: text(includingTimestamps: includingTimestamps), description: nil, wordLimit: wordLimit)
  }
}
