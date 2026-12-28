import Foundation

/// Perform the **Transcribe Recording** Action: transcribe one Recording and
/// render its Transcript as the text a shortcut receives.
///
/// It is the Action's whole behaviour, kept apart from the App Intent that
/// Shortcuts calls so that what the Action returns, reports and fails with
/// can be specified without an intent runtime.
public struct TranscribeRecordingAction<R: Recognizer & Sendable>: Sendable {
  private let line: Line<R>

  /// Create an Action whose Transcriptions go through `line`, which has to be the
  /// one the rest of the app uses.
  public init(line: Line<R>) {
    self.line = line
  }

  /// Transcribe `recording`, next in the Line, and return its text, one line per
  /// Segment, each led by the time at which it starts when `includingTimestamps`
  /// is set.
  ///
  /// `report` is given the fraction of the Recording processed, from 0 to 1,
  /// each time another Block of it has been recognized. The Action's caller
  /// relays that to the system, which ends a long-running intent that stops
  /// saying how far it has got (ADR 0001).
  ///
  /// - Throws: `CancellationError` when the shortcut that asked for the
  ///   Transcription is stopped, and otherwise the `TranscriptionFailure` it
  ///   ended with.
  public func text(
    of recording: URL, includingTimestamps: Bool,
    reporting report: @Sendable (Double) -> Void = { _ in }
  ) async throws -> String {
    let transcription = await line.transcribe(recording, .next, for: .shortcut)
    for await update in transcription.updates { report(update.fraction) }
    switch await transcription.ending {
    case .finished(let transcribed):
      return transcribed.transcript.text(includingTimestamps: includingTimestamps)
    case .cancelled: throw CancellationError()
    case .failed(let failure): throw failure
    }
  }
}
