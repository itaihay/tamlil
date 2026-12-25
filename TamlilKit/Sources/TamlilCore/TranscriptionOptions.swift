/// Hold what a person chooses about a Transcription when they hand over a
/// Recording.
public struct TranscriptionOptions: Equatable, Sendable {
  /// Whether each line of the Transcript is prefixed with the time at which it
  /// starts. It says only how the text is shown, so it can be changed on a
  /// finished Transcript.
  public var includesTimestamps: Bool

  /// Choose the options, which are timestamps for whoever has not chosen.
  public init(includesTimestamps: Bool = true) {
    self.includesTimestamps = includesTimestamps
  }
}
