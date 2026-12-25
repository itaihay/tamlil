import Foundation

/// Hold one span of speech in a Recording, with the text spoken in it.
///
/// Times are seconds from the start of the Recording.
public struct Segment: Equatable, Sendable {
  public let start: TimeInterval
  public let end: TimeInterval
  public let text: String

  /// Describe the speech between `start` and `end` as `text`.
  public init(start: TimeInterval, end: TimeInterval, text: String) {
    self.start = start
    self.end = end
    self.text = text
  }

  /// Assemble the Segment for the speech a recognizer heard between two
  /// pauses, so that every recognizer places its Segments the same way.
  ///
  /// `tokenTimes` holds the time of each recognized token, counted from
  /// `offset`, which is where in the Recording the recognizer last started
  /// over. The result is `nil` when nothing was said.
  public init?(text: String, tokenTimes: [TimeInterval], offset: TimeInterval) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    self.init(
      start: offset + (tokenTimes.first ?? 0), end: offset + (tokenTimes.last ?? 0), text: text)
  }

  /// Write the Segment out as its line of a Transcript, prefixed with its
  /// start time when `includingTimestamp` is set.
  public func line(includingTimestamp: Bool) -> String {
    prefix(includingTimestamp: includingTimestamp) + text
  }

  /// Return what comes before the text in that line, which is nothing without
  /// the timestamp.
  public func prefix(includingTimestamp: Bool) -> String {
    includingTimestamp ? "[\(Self.timestamp(start))] " : ""
  }

  /// Write `time` as minutes and seconds, led by hours once there are any.
  private static func timestamp(_ time: TimeInterval) -> String {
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

  /// Wrap Segments that are already in the order spoken.
  public init(segments: [Segment]) {
    self.segments = segments
  }

  /// Write the Transcript out with one Segment per line, each prefixed
  /// with its start time when `includingTimestamps` is set.
  public func text(includingTimestamps: Bool) -> String {
    segments.map { $0.line(includingTimestamp: includingTimestamps) }.joined(separator: "\n")
  }
}
