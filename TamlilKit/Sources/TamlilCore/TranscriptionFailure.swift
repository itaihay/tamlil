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

  /// The Recording was shared to Tamlil while Tamlil was at work on
  /// another, and was turned away.
  case alreadyTranscribing

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .unreadableRecording: "This recording's format isn't supported."
    case .interrupted: "Transcription was interrupted. Open Tamlil to transcribe this recording."
    // It stays on the screen after the work that is running has ended, so
    // it must read as true both before and after.
    case .alreadyTranscribing:
      "The recording you shared wasn't transcribed, because Tamlil works on one recording "
        + "at a time. Share it again once it has finished the current one."
    // The one condition the app's screen already has words for, borrowed so
    // that a model that will not load reads the same wherever it is met.
    case .modelUnavailable: ModelStatus.failed.message
    }
  }
}
