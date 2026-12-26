import Foundation

/// Say how one Transcription ended.
public enum TranscriptionEnding: Equatable, Sendable {
  case finished(Transcript)

  /// Whoever asked for it no longer wants it.
  case cancelled

  case failed(TranscriptionFailure)

  var isFinished: Bool {
    if case .finished = self { true } else { false }
  }
}

/// Follow one Transcription that the Line was asked for, and cancel it.
///
/// It is what `Line.transcribe(_:_:for:)` returns, at once, whether or not the
/// Transcription's turn has come.
@MainActor
public final class Transcription {
  /// How far it has got and the text so far, after each Block. It finishes when
  /// the Transcription ends, and is for one follower.
  ///
  /// On a screen only the latest update counts, so a follower that falls behind
  /// skips the others. A shortcut gets every one, because each is a sign of life
  /// to the system (ADR 0001), and none carries any text.
  public nonisolated let updates: AsyncStream<TranscriptionUpdate>

  /// Called when its turn has come, before any of the Recording is read. It may
  /// still be cancelled then, and none of it is.
  ///
  /// Set it as soon as the Line has returned the Transcription. The same goes for
  /// `onEnd`.
  public var onStart: (@MainActor () -> Void)?

  /// Called once with its ending, before the background task is let go. What has
  /// to be on disk should be written here, because the system may suspend the app
  /// right after.
  public var onEnd: (@MainActor (TranscriptionEnding) -> Void)?

  let recording: URL
  let audience: TranscriptionAudience

  /// Its part in the shared background task, if there is one.
  var member: ContinuedTranscriptions.Member?

  /// What feeds the Recording to the recognizer, once its turn has come.
  var work: Task<Transcript, any Error>?

  private let reports: AsyncStream<TranscriptionUpdate>.Continuation
  private var result: TranscriptionEnding?
  private var awaiting: [CheckedContinuation<TranscriptionEnding, Never>] = []

  init(of recording: URL, for audience: TranscriptionAudience) {
    self.recording = recording
    self.audience = audience
    (updates, reports) = AsyncStream.makeStream(bufferingPolicy: audience.buffering)
  }

  /// How it ended, once it has.
  ///
  /// Cancelling a task that awaits this cancels the Transcription.
  public var ending: TranscriptionEnding {
    get async {
      await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
          if let result {
            continuation.resume(returning: result)
          } else {
            awaiting.append(continuation)
          }
        }
      } onCancel: {
        Task { @MainActor in cancel() }
      }
    }
  }

  /// End it as cancelled, at once, or leave it as it is if it has ended.
  ///
  /// If it is running, the next in the Line starts when the Block in hand is done.
  public func cancel() {
    end(.cancelled)
  }

  var hasEnded: Bool { result != nil }

  /// Pass `update` on to whoever follows it and to the background task.
  func deliver(_ update: TranscriptionUpdate) {
    guard !hasEnded else { return }
    reports.yield(update)
    member?.report(update.fraction)
  }

  /// End it as interrupted if it is running. One that is waiting has lost
  /// nothing.
  func interrupt() {
    if work != nil { end(.failed(.interrupted)) }
  }

  /// End it as `ending`, stopping what is left of its work. Only the first call
  /// counts.
  func end(_ ending: TranscriptionEnding) {
    guard !hasEnded else { return }
    result = ending
    work?.cancel()
    reports.finish()
    let tell = onEnd
    // They usually hold on to whoever holds on to this.
    onStart = nil
    onEnd = nil
    tell?(ending)
    member?.end(finished: ending.isFinished)
    for continuation in awaiting { continuation.resume(returning: ending) }
    awaiting = []
  }
}
