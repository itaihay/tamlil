/// Say where a Transcription, or the making of a Summary, stands, on the page of its Recording, in place of a
/// Transcript that is not there yet or that never came about.
public struct Standing: Equatable, Sendable {
  /// What there is to know first, such as "Transcription was interrupted".
  public let title: String

  /// What that means for the person: what became of the Recording, and what they can do.
  public let explanation: String

  /// Say `title`, and below it `explanation`.
  public init(title: String, explanation: String) {
    self.title = title
    self.explanation = explanation
  }

  /// A Transcription that nobody has asked for yet.
  public static let notStarted = Standing(
    title: "Not started", explanation: "Tap Transcribe to choose the options and start.")

  /// A Transcription that has yet to be given its turn.
  public static let waiting = Standing(
    title: "Waiting its turn", explanation: "It starts by itself. You can leave Tamlil meanwhile.")

  /// A Transcription that is running.
  public static let running = Standing(
    title: "Transcribing…",
    explanation: "You can leave Tamlil. It carries on in the background.")

  /// Another Transcription of a Recording that has a Transcript, which has yet to be given its
  /// turn.
  static let anotherWaiting = Standing(
    title: "Waiting its turn",
    explanation: "It starts by itself. You can read this transcript meanwhile.")

  /// Another Transcription of a Recording that has a Transcript, which is running.
  static let anotherRunning = Standing(
    title: "Transcribing again…", explanation: "You can read this transcript meanwhile.")

  /// A Speaker Detection whose turn has yet to come, while the Transcript can be read below it.
  public static let waitingForSpeakers = Standing(
    title: "Waiting to detect speakers",
    explanation: "It starts by itself. You can read, copy and share the text meanwhile, or leave "
      + "Tamlil.")

  /// A Speaker Detection that is running, while the Transcript can be read below it.
  public static let detectingSpeakers = Standing(
    title: "Detecting speakers…",
    explanation: "You can read, copy and share the text meanwhile, or leave Tamlil.")

  /// A Speaker Detection that failed or was interrupted. Which of the two it was is no matter to
  /// the person, whose text is there.
  public static let speakersNotDetected = Standing(
    title: "Speakers couldn't be detected", explanation: "The text below is complete.")

  /// A Summary whose turn has yet to come.
  public static let summaryWaiting = Standing(
    title: "Waiting its turn",
    explanation: "It starts by itself. You can close this and use Tamlil meanwhile.")

  /// A Summary that is being made.
  public static let summarizing = Standing(
    title: "Summarizing…",
    explanation: "You can close this and use Tamlil meanwhile. The summary is saved with the "
      + "recording.")

  /// A file that cannot be read as audio.
  public static let unreadable = Standing(
    title: "Transcription failed", explanation: TranscriptionFailure.unreadableRecording.message)

  /// All of it as VoiceOver reads it out when the page opens, with how far a running
  /// Transcription is.
  public func spokenText(progress: Double? = nil) -> String {
    let title = progress.map { "\(title) \(percentageText($0))" } ?? title
    // An ellipsis ends a sentence by itself.
    return "\(title)\(title.hasSuffix("…") ? "" : ".") \(explanation)"
  }
}

extension Entry.State {
  /// What the page of a Recording in this state says, or `nil` for a finished one, which has
  /// its Transcript to show.
  ///
  /// Why a Transcription failed is not kept with the Recording, so it is not told.
  public var standing: Standing? {
    switch self {
    case .notStarted: .notStarted
    case .waiting: .waiting
    case .transcribing: .running
    case .finished: nil
    case .failed:
      .unfinished("Transcription failed", because: "Something went wrong before it finished.")
    case .cancelled:
      .unfinished("Transcription was cancelled", because: "You stopped it before it finished.")
    case .interrupted:
      // Nobody tells Tamlil which of the two it was.
      .unfinished(
        "Transcription was interrupted",
        because: "The system stopped it, or Tamlil was closed, before it finished.")
    }
  }
}

extension Standing {
  /// Say what happened to the Transcription of a Recording that is kept.
  fileprivate static func unfinished(_ title: String, because reason: String) -> Standing {
    Standing(
      title: title,
      explanation: "\(reason) The recording is safe, and trying again puts it ahead of the ones "
        + "that are waiting.")
  }
}
