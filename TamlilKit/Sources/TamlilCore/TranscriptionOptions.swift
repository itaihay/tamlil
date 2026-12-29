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

  /// How many Speakers the person said there are at most when they asked for them to be detected,
  /// or `nil` for Automatic. Trying again goes by it too.
  ///
  /// So far only detecting them again asks for it. What is chosen once they were detected is in
  /// their `Labelling`.
  public var speakerLimit: Int?

  /// Choose the options, which for whoever has not chosen are timestamps and no
  /// Speaker Detection.
  public init(
    includesTimestamps: Bool = true, detectsSpeakers: Bool = false, includesSpeakers: Bool = true,
    speakerLimit: Int? = nil
  ) {
    self.includesTimestamps = includesTimestamps
    self.detectsSpeakers = detectsSpeakers
    self.includesSpeakers = includesSpeakers
    self.speakerLimit = speakerLimit
  }
}
