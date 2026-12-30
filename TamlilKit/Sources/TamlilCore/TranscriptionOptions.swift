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
  /// It has no effect unless `detectsSpeakers`, or if it is not one of `Labelling.speakerLimits`,
  /// and is not kept with the Recording then. What is chosen once they were detected is in their
  /// `Labelling`, and leaves this as it is.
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

  /// Refuse a `speakerLimit` that would have no effect though Speakers are to be detected, which
  /// only a shortcut can ask for, since the screens offer no other.
  ///
  /// - Throws: `TranscriptionFailure.speakerLimitNotAllowed`.
  public func checkSpeakerLimit() throws {
    if detectsSpeakers, speakerLimit != effectiveSpeakerLimit {
      throw TranscriptionFailure.speakerLimitNotAllowed
    }
  }

  /// The `speakerLimit` that is kept with a Recording and gone by, which is `nil` where that has
  /// no effect.
  var effectiveSpeakerLimit: Int? {
    guard detectsSpeakers, let speakerLimit, Labelling.speakerLimits.contains(speakerLimit)
    else { return nil }
    return speakerLimit
  }
}
