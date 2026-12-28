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
  /// Return its lines: one for each Segment, or several where one Speaker of the `labelling`
  /// stops and another carries on alone. Without one they have no Speakers and are the Segments
  /// as they were saved, which is how labels are hidden.
  ///
  /// Speakers are numbered by the first line each has, so one who is only heard while others talk
  /// takes no number.
  public func lines(labelledBy labelling: Labelling? = nil) -> [SpokenLine] {
    guard let labelling else {
      return segments.map { SpokenLine(start: $0.start, text: $0.text) }
    }
    let conversation = Conversation(labelling.turns)
    var numbers: [Int: Int] = [:]
    return segments.flatMap(conversation.parts).map { part in
      let speaker = part.voice.map { voice in
        let number = numbers[voice, default: numbers.count + 1]
        numbers[voice] = number
        return Speaker(voice: voice, number: number, name: labelling.names[voice])
      }
      return SpokenLine(
        start: part.start, speaker: speaker,
        text: part.text.trimmingCharacters(in: Word.spaces))
    }
  }
}

/// One Speaker of a Transcript as the list of them shows it.
public struct ListedSpeaker: Identifiable, Equatable, Sendable {
  public let speaker: Speaker

  /// The longest line they have, by which the person can tell who they are.
  public let sample: String

  /// The voice of the Speaker, which stays the same whatever they are called.
  public var id: Int { speaker.voice }
}

extension Sequence where Element == SpokenLine {
  /// Everybody who has a line here, by their numbers. One who is only heard while others talk
  /// has none, and is not among them.
  public var speakers: [ListedSpeaker] {
    var longest: [Speaker: (text: String, length: Int)] = [:]
    for line in self {
      guard let speaker = line.speaker else { continue }
      let length = line.text.count
      if length > longest[speaker]?.length ?? -1 { longest[speaker] = (line.text, length) }
    }
    return longest.map { ListedSpeaker(speaker: $0.key, sample: $0.value.text) }
      .sorted { $0.speaker.number < $1.speaker.number }
  }
}

extension RandomAccessCollection where Element == SpokenLine {
  /// Return the place of the line that begins with, or holds, what `line` begins with.
  ///
  /// That is one of the same Transcript as these, with its Speakers shown where they are hidden
  /// here or the other way around. A page keeps its place by it when its lines change.
  public func index(showing line: SpokenLine) -> Index? {
    index(heardAt: line.start) ?? indices.first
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
