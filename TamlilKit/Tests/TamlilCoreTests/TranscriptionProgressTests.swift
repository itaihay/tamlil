import Foundation
import Testing

import TamlilCore

/// Specify how a Transcription's progress reaches the system that watches a
/// long-running intent.
@Suite struct TranscriptionProgressTests {
  /// Guard the reading the system takes: the fraction the Transcription
  /// reports is the fraction the `Progress` shows.
  @Test func showsTheFractionOfTheRecordingProcessed() {
    let progress = Progress()
    let reporter = TranscriptionProgress(progress)

    reporter.record(0.25)

    #expect(progress.fractionCompleted == 0.25)
    #expect(!progress.isFinished)
  }

  /// Guard the end: a Transcription that processed the whole Recording
  /// leaves a `Progress` the system reads as finished.
  @Test func finishesTheProgressWhenTheWholeRecordingHasBeenProcessed() {
    let progress = Progress()
    let reporter = TranscriptionProgress(progress)

    reporter.record(1)

    #expect(progress.fractionCompleted == 1)
    #expect(progress.isFinished)
  }

  /// Guard the start: a Transcription that has reported nothing yet shows as
  /// begun but not advanced, rather than as indeterminate.
  @Test func startsAtNoneOfTheRecordingProcessed() {
    let progress = Progress()

    _ = TranscriptionProgress(progress)

    #expect(progress.fractionCompleted == 0)
    #expect(!progress.isIndeterminate)
  }
}
