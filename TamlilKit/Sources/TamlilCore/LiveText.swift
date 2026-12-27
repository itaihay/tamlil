/// Hold what a Transcription still under way has recognized so far.
///
/// It is not a Transcript, which exists only once the Transcription has
/// finished.
public struct LiveText: Equatable, Sendable {
  /// The Segments that have ended, in the order spoken. They never change:
  /// later text only adds to them.
  public let segments: [Segment]

  /// The speech since the last Segment ended, whose words may still change
  /// and whose end moves on with them, or `nil` when there is none.
  public let unfinished: Segment?

  /// Hold the ended `segments` and the one still being spoken. Both may be
  /// left out, as they are before anything has been recognized.
  public init(segments: [Segment] = [], unfinished: Segment? = nil) {
    self.segments = segments
    self.unfinished = unfinished
  }
}

/// Describe where a Transcription stands after one more Block.
///
/// Each update carries everything recognized so far and not merely what is
/// new, so whoever follows a Transcription may skip any but the latest.
public struct TranscriptionUpdate: LineUpdate, Equatable {
  /// How much of the Recording has been processed, from 0 to 1.
  public let fraction: Double
  public let text: LiveText

  /// Describe a Transcription that has processed `fraction` of its Recording
  /// and recognized `text` in it.
  public init(fraction: Double, text: LiveText) {
    self.fraction = fraction
    self.text = text
  }
}
