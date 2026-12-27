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

  /// A Transcription that has yet to be given its turn.
  public static let waiting = Standing(
    title: "Waiting its turn", explanation: "It starts by itself. You can leave Tamlil meanwhile.")

  /// A Transcription that is running.
  public static let running = Standing(
    title: "Transcribing…",
    explanation: "You can leave Tamlil. It carries on in the background.")

  /// A Summary whose turn has yet to come.
  public static let summaryWaiting = Standing(
    title: "Waiting its turn",
    explanation: "It starts by itself. You can close this and use Tamlil meanwhile.")

  /// A Summary that is being made.
  public static let summarizing = Standing(
    title: "Summarizing…",
    explanation: "You can close this and use Tamlil meanwhile. The summary is saved with the "
      + "recording.")

  /// A Summary that is being made of a Recording which is not in the Library.
  public static let summarizingUnsaved = Standing(
    title: "Summarizing…",
    explanation: "You can close this meanwhile. The summary is lost if the recording isn't saved.")

  /// All of it as VoiceOver reads it out when the page opens, with how far a running
  /// Transcription is.
  public func spokenText(progress: Double? = nil) -> String {
    let title = progress.map { "\(title) \(percentageText($0))" } ?? title
    // An ellipsis ends a sentence by itself.
    return "\(title)\(title.hasSuffix("…") ? "" : ".") \(explanation)"
  }
}

extension Entry.State {
  /// What the page of an Entry in this state says, or `nil` for a finished one, which has
  /// its Transcript to show.
  ///
  /// Why a Transcription failed is not kept with the Entry, so it is not told.
  public var standing: Standing? {
    switch self {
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

extension TranscriptionFailure {
  /// What the page of a Recording that is not in the Library says after this failure, in
  /// the words of `message`.
  ///
  /// It does not call the Recording safe, since nothing keeps it.
  public var standing: Standing {
    switch self {
    case .interrupted:
      // Its sentence has a heading of its own.
      Standing(
        title: "Transcription was interrupted",
        explanation: "Open Tamlil to transcribe this recording.")
    case .unreadableRecording, .modelUnavailable, .alreadyTranscribing:
      Standing(title: "Transcription failed", explanation: message)
    }
  }
}

extension Standing {
  /// Say what happened to the Transcription of an Entry, whose Recording is kept.
  fileprivate static func unfinished(_ title: String, because reason: String) -> Standing {
    Standing(
      title: title,
      explanation: "\(reason) The recording is safe, and trying again puts it ahead of the ones "
        + "that are waiting.")
  }
}
