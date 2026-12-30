/// Why a Transcription produced no Transcript, in the words shown for it.
///
/// Every place a person meets a failed Transcription — the app's screen, and
/// the **Transcribe Recording** Action in Shortcuts — says it in these
/// words, so the two never drift apart.
public enum TranscriptionFailure: LineFailure, Equatable, CaseIterable, Sendable {
  /// The Recording could not be read as audio at all.
  case unreadableRecording

  /// The system ended the run before the Transcription had finished.
  case interrupted

  /// The speech model could not be loaded, so nothing can be transcribed.
  case modelUnavailable

  /// The larger speech model, or what words of Tags need of the other, could not be loaded or
  /// stopped working, as when there is too little memory for it.
  case modelFailed

  /// Another Transcript of a Recording that has one could not be written to disk.
  case notSaved

  /// No words were recognized in a Recording that has a Transcript with words in it, which is
  /// kept.
  case nothingHeard

  /// A shortcut asked for a number of Speakers that is not one of `Labelling.speakerLimits`, so
  /// nothing was started.
  case speakerLimitNotAllowed

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .unreadableRecording: "This recording's format isn't supported."
    case .interrupted: "Transcription was interrupted. Open Tamlil to transcribe this recording."
    // The one condition the app's screen already has words for, borrowed so
    // that a model that will not load reads the same wherever it is met.
    case .modelUnavailable: ModelStatus.failed.message
    case .notSaved: "The transcript couldn't be saved. Check that there is enough free space."
    case .nothingHeard: "No speech was found this time, so the transcript stayed as it was."
    case .speakerLimitNotAllowed:
      "The number of speakers can be from \(Labelling.speakerLimits.lowerBound) to "
        + "\(Labelling.speakerLimits.upperBound), or empty for Automatic."
    case .modelFailed:
      "The speech model stopped working. Try again, or choose the other model in Settings."
    }
  }
}
