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

  /// Guard against the system reading the work as over while the recognizer
  /// still has to turn what it heard into Segments: the whole of the
  /// Recording processed is not yet the whole of the work.
  @Test func staysShortOfFinishedOnceTheWholeRecordingHasBeenProcessed() {
    let progress = Progress()
    let reporter = TranscriptionProgress(progress)

    reporter.record(1)

    #expect(!progress.isFinished)
    #expect(progress.fractionCompleted > 0.99)
  }

  /// Guard that a fraction beyond the whole, which a Recording whose length
  /// could only be estimated may yield, is no more finished than the whole.
  @Test func staysShortOfFinishedForAFractionBeyondTheWhole() {
    let progress = Progress()
    let reporter = TranscriptionProgress(progress)

    reporter.record(1.5)

    #expect(!progress.isFinished)
  }

  /// Guard the start: a Transcription that has reported nothing yet shows as
  /// begun but not advanced, rather than as indeterminate.
  @Test func startsAtNoneOfTheRecordingProcessed() {
    let progress = Progress()

    _ = TranscriptionProgress(progress)

    #expect(progress.fractionCompleted == 0)
    #expect(!progress.isIndeterminate)
  }

  /// Guard the small steps of long work, such as one word of a Summary: each has to change
  /// what the system reads, or the intent seems to have gone quiet.
  @Test func showsAStepOfAFewTenThousandths() {
    let progress = Progress()
    let reporter = TranscriptionProgress(progress)

    reporter.record(0.5)
    let before = progress.completedUnitCount
    reporter.record(0.5002)

    #expect(progress.completedUnitCount > before)
  }
}
