/// Hold what a person chooses about a Transcription when they hand over a
/// Recording.
public struct TranscriptionOptions: Equatable, Sendable {
  /// Whether each line of the Transcript is prefixed with the time at which it
  /// starts. It says only how the text is shown, so it can be changed on a
  /// finished Transcript.
  public var includesTimestamps: Bool

  /// Whether its Speakers are detected once the text is there. Changing it on a
  /// finished Transcript detects nothing.
  public var detectsSpeakers: Bool

  /// Whether each line is prefixed with its Speaker, if those were detected. It
  /// too says only how the text is shown.
  public var includesSpeakers: Bool

  /// Choose the options, which for whoever has not chosen are timestamps and no
  /// Speaker Detection.
  public init(
    includesTimestamps: Bool = true, detectsSpeakers: Bool = false, includesSpeakers: Bool = true
  ) {
    self.includesTimestamps = includesTimestamps
    self.detectsSpeakers = detectsSpeakers
    self.includesSpeakers = includesSpeakers
  }
}
