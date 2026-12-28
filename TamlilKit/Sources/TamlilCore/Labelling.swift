import Foundation

/// Hold what one Speaker Detection found in a Recording, for one Transcript of it.
///
/// It is kept beside the Transcript and never changes it (ADR 0005). What was detected is kept as
/// it was heard, and which line is whose is worked out when the Transcript is shown. What the
/// person says of the Speakers since is kept apart from that, so that it can be taken back.
public struct Labelling: Equatable, Sendable {
  /// The models that heard it. A Transcript has at most one Labelling for each pair.
  public let models: SpeakerModels

  /// Who talks when, in seconds from the start of the Recording, in the order they start.
  public let turns: [SpeakerTurn]

  /// What the person calls the Speakers they gave a name to, by the voice of each. Two may have
  /// the same name, and are two all the same.
  public private(set) var names: [Int: String]

  /// Hold the `turns` that `models` heard, in any order, and the `names` given to them since.
  public init(models: SpeakerModels, turns: [SpeakerTurn], names: [Int: String] = [:]) {
    self.models = models
    self.names = names
    self.turns = turns.sorted { ($0.start, $0.end, $0.voice) < ($1.start, $1.end, $1.voice) }
  }

  /// Call the Speaker who is `voice` what the person `typed`, or by their number again if that
  /// is blank.
  ///
  /// It becomes one line without spaces around it, since it stands in a line of the Transcript,
  /// and a name that is pasted may have line breaks in it.
  public mutating func name(_ voice: Int, _ typed: String) {
    let name = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    names[voice] = name.isEmpty ? nil : name
  }

  /// Whether the same was heard as in `other`, so that a voice is the same Speaker in both.
  public func isSameDetection(as other: Labelling) -> Bool {
    models == other.models && turns == other.turns
  }
}

/// One person heard in a Recording, as a line of its Transcript names them.
public struct Speaker: Hashable, Sendable {
  /// What the Labelling knows them by.
  public let voice: Int

  /// Their place in the order in which they first have a line, from 1.
  public let number: Int

  /// What the person calls them, or `nil` if they go by their number.
  public let name: String?

  /// What they are called without a name, in Hebrew, for a line to read from right to left
  /// wherever it is pasted. It tells apart two who have the same name.
  public var numberLabel: String { "דובר \(number)" }

  /// What they are called in the text.
  public var label: String { name ?? numberLabel }

  /// Name the Speaker `number`, who is `voice` in the Labelling, and has a `name` if the person
  /// gave them one.
  public init(voice: Int, number: Int, name: String? = nil) {
    self.voice = voice
    self.number = number
    self.name = name
  }
}
