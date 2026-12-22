import Foundation

/// Perform the **Transcribe Recording** Action: transcribe one Recording and
/// render its Transcript as the text a shortcut receives.
///
/// It is the Action's whole behaviour, kept apart from the App Intent that
/// Shortcuts calls so that what the Action returns, reports and fails with
/// can be specified without an intent runtime.
public struct TranscribeRecordingAction<R: Recognizer & Sendable>: Sendable {
  private let transcriber: Transcriber<R>

  /// Create an Action that transcribes through `transcriber`.
  ///
  /// Pass the transcriber the rest of the app transcribes through: that, and
  /// nothing else, is what keeps the Action's Transcriptions and the app
  /// screen's from running at the same time.
  public init(transcriber: Transcriber<R>) {
    self.transcriber = transcriber
  }

  /// Transcribe `recording` and return its text, one line per Segment, each
  /// led by the time at which it starts when `includingTimestamps` is set.
  ///
  /// `report` is given the fraction of the Recording processed, from 0 to 1,
  /// each time another Block of it has been recognized. The Action's caller
  /// relays that to the system, which ends a long-running intent that stops
  /// saying how far it has got (ADR 0001).
  ///
  /// - Throws: `CancellationError` when the shortcut that asked for the
  ///   Transcription is stopped; `TranscriptionFailure.unreadableRecording`
  ///   when it ends any other way, since every remaining way for it to fail
  ///   is a Recording the engine cannot be given.
  public func text(
    of recording: URL, includingTimestamps: Bool,
    reporting report: @Sendable (Double) -> Void = { _ in }
  ) async throws -> String {
    do {
      return try await transcriber.transcribe(recording, progress: report)
        .text(includingTimestamps: includingTimestamps)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      throw TranscriptionFailure.unreadableRecording
    }
  }
}
