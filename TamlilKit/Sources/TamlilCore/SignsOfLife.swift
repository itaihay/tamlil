/// Tell the system how far an Action has got, or a Transcription for a screen, and never go quiet
/// for long, since it ends a long-running intent that does (ADR 0001), and a background task too.
///
/// The engines say nothing in some of what they do: while a model is loaded, and while a Stretch is
/// first searched for speech. Then a very small step is reported all the same, and what is really
/// done is caught up with later.
@MainActor
final class SignsOfLife {
  /// The longest either goes without a report. The first look at a Stretch took 7 to 9 seconds
  /// on a computer and may take a phone several times that, and the system ends a background task
  /// after about 30 seconds of silence. It is provisional until #49 has measured it on the phone.
  nonisolated static let longestSilence: Duration = .seconds(10)

  /// How large that step is. `TranscriptionProgress` shows it, and yet ten minutes of silence take
  /// up only 3% of the whole.
  private static let step = 0.0005

  private let report: @MainActor (Double) -> Void
  private let silence: Duration

  /// The most that was reported.
  private var fraction = 0.0

  /// When something further than before was last reported.
  private var moved = ContinuousClock.now

  /// Pass what is recorded on to `report`, and go without that no longer than `silence`.
  init(reporting report: @escaping @MainActor (Double) -> Void, within silence: Duration) {
    self.report = report
    self.silence = silence
  }

  /// Report that `fraction` of the whole is done, from 0 to 1, or what was reported before if that
  /// is more.
  func record(_ fraction: Double) {
    if fraction > self.fraction {
      self.fraction = fraction
      moved = .now
    }
    report(self.fraction)
  }

  /// Break each silence with a small step that never comes to the whole, until the task is
  /// cancelled.
  func breakSilences() async {
    while (try? await Task.sleep(until: moved + silence, clock: .continuous)) != nil {
      guard moved + silence <= .now else { continue }
      record(fraction + min(Self.step, (1 - fraction) / 2))
      // Once the whole is reported there is no further step.
      moved = .now
    }
  }
}

extension LineWork {
  /// Follow it to its end, and tell `report` how much of the whole is done, from 0 to 1, all the
  /// while: as it waits its turn, as it is worked on, and whenever neither has got further for as
  /// long as `silence`.
  ///
  /// It is for an Action, and has to be called as soon as the Line has returned the work.
  /// Cancelling the task that awaits it cancels the work.
  func ending(
    reporting report: @escaping @Sendable (Double) -> Void,
    within silence: Duration = SignsOfLife.longestSilence
  ) async -> Ending {
    let signs = SignsOfLife(reporting: { report($0) }, within: silence)
    onWait = { signs.record($0) }
    let quiet = Task { await signs.breakSilences() }
    defer { quiet.cancel() }
    for await update in updates { signs.record(waited + (1 - waited) * update.fraction) }
    return await ending
  }
}
