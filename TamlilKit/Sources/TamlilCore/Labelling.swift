import Foundation

/// Hold what one Speaker Detection found in a Recording, for one Transcript of it.
///
/// It is kept beside the Transcript and never changes it (ADR 0005). What was detected is kept as
/// it was heard, and which line is whose is worked out when the Transcript is shown.
public struct Labelling: Equatable, Sendable {
  /// The models that heard it. A Transcript has at most one Labelling for each pair.
  public let models: SpeakerModels

  /// Who talks when, in seconds from the start of the Recording, in the order they start.
  public let turns: [SpeakerTurn]

  /// Hold the `turns` that `models` heard, in any order.
  public init(models: SpeakerModels, turns: [SpeakerTurn]) {
    self.models = models
    self.turns = turns.sorted { ($0.start, $0.end, $0.voice) < ($1.start, $1.end, $1.voice) }
  }
}

/// One person heard in a Recording, as a line of its Transcript names them.
public struct Speaker: Hashable, Sendable {
  /// What the Labelling knows them by.
  public let voice: Int

  /// Their place in the order in which they first have a line, from 1.
  public let number: Int

  /// What they are called in the text, in Hebrew, for a line to read from right to left wherever
  /// it is pasted.
  public var label: String { "דובר \(number)" }

  /// Name the Speaker `number`, who is `voice` in the Labelling.
  public init(voice: Int, number: Int) {
    self.voice = voice
    self.number = number
  }
}
