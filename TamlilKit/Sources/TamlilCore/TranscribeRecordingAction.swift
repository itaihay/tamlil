import Foundation

/// Perform the **Transcribe Recording** Action: transcribe one Recording, detect its Speakers if
/// that is asked for, and render its Transcript as the text a shortcut receives.
///
/// It is the Action's whole behaviour, kept apart from the App Intent that
/// Shortcuts calls so that what the Action returns, reports and fails with
/// can be specified without an intent runtime.
public struct TranscribeRecordingAction<R: Recognizer & Sendable>: Sendable {
  private let line: Line<R>
  private let longestSilence: Duration

  /// Create an Action whose Transcriptions go through `line`, which has to be the
  /// one the rest of the app uses. It goes without a report no longer than
  /// `longestSilence`, or than the system is thought to bear if that is left out.
  public init(line: Line<R>, longestSilence: Duration? = nil) {
    self.line = line
    self.longestSilence = longestSilence ?? SignsOfLife.longestSilence
  }

  /// Transcribe `recording`, next in the Line, and return its text, one line per
  /// Segment, each led by the time at which it starts when `includingTimestamps`
  /// is set.
  ///
  /// With `detectingSpeakers` each line is led by its Speaker as well, and a new one begins where
  /// the Speaker changes, as on the screen. If they can't be detected, the text is the same as
  /// without it, since it is worth having all the same.
  ///
  /// It is helped by `words`, those of the Tags that the shortcut chose.
  ///
  /// `report` is given the fraction that is done, from 0 to 1, throughout: while the Action waits
  /// its turn, for each Block that is recognized, while Speakers are detected, and when none of
  /// those has got further for a while. The Action's caller relays that to the system, which ends
  /// a long-running intent that stops saying how far it has got (ADR 0001).
  ///
  /// - Throws: `CancellationError` when the shortcut that asked for the
  ///   Transcription is stopped, and otherwise the `TranscriptionFailure` it
  ///   ended with.
  public func text(
    of recording: URL, includingTimestamps: Bool, detectingSpeakers: Bool = false,
    helpedBy words: [String] = [],
    reporting report: @escaping @Sendable (Double) -> Void = { _ in }
  ) async throws -> String {
    switch await ending(
      of: recording, detectingSpeakers: detectingSpeakers, helpedBy: words, reporting: report)
    {
    case .finished(let transcribed):
      guard case .found(let labelling) = transcribed.speakers else {
        // Being stopped can look like a failure to detect them, and is not to give any text.
        if transcribed.speakers == .failed { try Task.checkCancellation() }
        return transcribed.transcript.text(includingTimestamps: includingTimestamps)
      }
      return transcribed.transcript.lines(labelledBy: labelling)
        .text(includingTimestamps: includingTimestamps)
    case .cancelled: throw CancellationError()
    case .failed(let failure): throw failure
    }
  }

  /// Put the Transcription in the Line, and follow it from the start.
  @MainActor private func ending(
    of recording: URL, detectingSpeakers: Bool, helpedBy words: [String],
    reporting report: @escaping @Sendable (Double) -> Void
  ) async -> TranscriptionEnding {
    await line.transcribe(
      recording, .next, for: .shortcut, speakers: SpeakerRequest(isOn: detectingSpeakers),
      helpedBy: { words }
    )
    .ending(reporting: report, within: longestSilence)
  }
}
