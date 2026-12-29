import Foundation

/// Identify the two models that Speaker Detection works with, which together make a Labelling
/// what it is.
public struct SpeakerModels: Hashable, Sendable {
  /// Finds where somebody speaks, and where one voice gives way to another.
  public let segmentation: ModelID

  /// Tells whether two spans of speech are of the same voice.
  public let embedding: ModelID

  /// Identify the pair of `segmentation` and `embedding`.
  public init(segmentation: ModelID, embedding: ModelID) {
    self.segmentation = segmentation
    self.embedding = embedding
  }
}

/// Say that one voice talks from `start` to `end`. The turns of two voices can overlap.
///
/// A voice is a number that stands for what was detected, and means nothing by itself. It is
/// not the number that a Speaker is shown with, which `Labelling` works out.
public struct SpeakerTurn: Equatable, Sendable {
  /// Seconds from where the audio starts: the Recording, or the Stretch it was found in.
  public let start: TimeInterval
  public let end: TimeInterval

  public let voice: Int

  /// Describe `voice` as talking between `start` and `end`.
  public init(start: TimeInterval, end: TimeInterval, voice: Int) {
    self.start = start
    self.end = end
    self.voice = voice
  }
}

/// Hold what was heard in one Stretch.
public struct StretchVoices: Equatable, Sendable {
  /// Who talks when, in the order they start. An engine gives it in seconds from the start of the
  /// Stretch, and a Labelling holds it in seconds from the start of the Recording. The voice of
  /// each is its place among the `embeddings`.
  public let turns: [SpeakerTurn]

  /// What each voice sounds like, as a vector of length 1. The closer two of them point, the
  /// likelier they are of one person, also when they come from different Stretches. One that was
  /// heard too briefly to tell is a vector of zeros, which is close to nobody.
  public let embeddings: [[Float]]

  /// Hold the `turns` of the voices that sound like `embeddings`.
  public init(turns: [SpeakerTurn], embeddings: [[Float]]) {
    self.turns = turns
    self.embeddings = embeddings
  }
}

/// Tell the voices in a Recording apart.
///
/// This is the seam between Speaker Detection and its models, as `Recognizer` is for
/// Transcriptions: the engine target supplies the real one, and tests a scripted one. It only
/// ever hears one Stretch, and everything beyond that is the work of `TamlilCore` (ADR 0002).
public protocol SpeakerEngine: Sendable {
  /// The models it works with, which are known without loading them.
  var models: SpeakerModels { get }

  /// Return who talks when in `stretch`, which holds 16 kHz mono samples, loading the models
  /// if they are not in memory.
  ///
  /// `report` is given how much of it is done, from 0 to 1, as often as there is something to
  /// say. It may not be able to stop once it has begun.
  func voices(
    in stretch: [Float], reporting report: @escaping @Sendable (Double) -> Void
  ) async throws -> StretchVoices

  /// Let go of the models, which are loaded again when they are next needed.
  func release() async
}
