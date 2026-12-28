import Foundation

/// Hold one line of a Transcript as a person reads it: when it starts, who says it if that is
/// known, and what is said.
///
/// The page, Copy and Share, the search in the page, and the line that is heard all go by these,
/// and `Transcript.lines(labelledBy:)` is the only place that makes them.
public struct SpokenLine: Equatable, Sendable, Timed {
  public let start: TimeInterval

  /// Who says it, or `nil` where no Speaker is to be shown.
  public let speaker: Speaker?

  /// What is said, without the time and the Speaker.
  public let text: String

  /// Hold the `text` that `speaker` begins to say at `start`.
  public init(start: TimeInterval, speaker: Speaker? = nil, text: String) {
    self.start = start
    self.speaker = speaker
    self.text = text
  }

  /// When it starts, as minutes and seconds, led by hours once there are any.
  public var startText: String { Segment.timestamp(start) }

  /// What stands before the text to name its Speaker, or `nil` if it has none: "דובר 1:".
  public var speakerText: String? { speaker.map { "\($0.label):" } }

  /// The text led by its Speaker, if it has one.
  public var labelledText: String { speakerText.map { "\($0) \(text)" } ?? text }

  /// Write the line out as it is copied and shared, led by its time in brackets if that is
  /// included: "[0:03] דובר 1: שלום".
  public func written(includingTimestamp: Bool) -> String {
    includingTimestamp ? "[\(startText)] \(labelledText)" : labelledText
  }
}

extension Transcript {
  /// Return its lines, one for each Segment, each with the Speaker who talks for most of it by
  /// `labelling`. Without one they have no Speakers, which is how labels are hidden.
  ///
  /// Speakers are numbered by the first line each has, so one who is only heard while others talk
  /// takes no number.
  public func lines(labelledBy labelling: Labelling? = nil) -> [SpokenLine] {
    var numbers: [Int: Int] = [:]
    return segments.map { segment in
      let speaker = labelling?.voice(from: segment.start, to: segment.end).map { voice in
        let number = numbers[voice, default: numbers.count + 1]
        numbers[voice] = number
        return Speaker(voice: voice, number: number)
      }
      return SpokenLine(start: segment.start, speaker: speaker, text: segment.text)
    }
  }
}

extension Sequence where Element == SpokenLine {
  /// Write the lines out one below the other, as they are copied and shared.
  public func text(includingTimestamps: Bool) -> String {
    map { $0.written(includingTimestamp: includingTimestamps) }.joined(separator: "\n")
  }

  /// Write the lines out in the same way below the instructions for a Summary, for another app to
  /// write one.
  public func textWithSummaryInstructions(includingTimestamps: Bool) -> String {
    let template = SummaryTemplate.forOtherApps
    // The timestamps and the Speakers are no part of what was said, and would make the Summary
    // longer.
    let wordLimit = template.length.limit(for: map(\.text).joined(separator: "\n"))
    return template.prompt(
      for: text(includingTimestamps: includingTimestamps), description: nil, wordLimit: wordLimit)
  }
}
