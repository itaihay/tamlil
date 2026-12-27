import Testing

import TamlilCore

/// Specify what a page says in place of a Transcript that is not there yet, or that never
/// came about.
@Suite struct StandingTests {
  private let safe =
    "The recording is safe, and trying again puts it ahead of the ones that are waiting."

  /// Guard that a person is told to go and do something else, and not to sit and wait.
  @Test func saysThatTamlilCanBeLeftWhileATranscriptionIsUnderway() {
    #expect(
      Entry.State.waiting.standing
        == Standing(
          title: "Waiting its turn",
          explanation: "It starts by itself. You can leave Tamlil meanwhile."))
    #expect(
      Entry.State.transcribing.standing
        == Standing(
          title: "Transcribing…",
          explanation: "You can leave Tamlil. It carries on in the background."))
  }

  /// Guard against promising to keep the Summary of a Recording that nothing keeps.
  @Test func saysThatOnlyASavedRecordingKeepsItsSummary() {
    #expect(Standing.summarizing.explanation.contains("saved with the recording"))
    #expect(
      Standing.summarizingUnsaved.explanation
        == "You can close this meanwhile. The summary is lost if the recording isn't saved.")
  }

  /// Guard that the three ways not to finish are told apart, and that none leaves a
  /// person afraid for the Recording.
  @Test func saysWhatHappenedAndThatTheRecordingIsSafe() {
    #expect(
      Entry.State.failed.standing
        == Standing(
          title: "Transcription failed",
          explanation: "Something went wrong before it finished. \(safe)"))
    #expect(
      Entry.State.cancelled.standing
        == Standing(
          title: "Transcription was cancelled",
          explanation: "You stopped it before it finished. \(safe)"))
    #expect(
      Entry.State.interrupted.standing
        == Standing(
          title: "Transcription was interrupted",
          explanation: "The system stopped it, or Tamlil was closed, before it finished. \(safe)"))
  }

  /// Guard that a shared Recording, which nothing keeps, is not said to be safe, and that
  /// the sentences are the ones a person meets elsewhere.
  @Test func saysWhyASharedRecordingHasNoTranscript() {
    #expect(
      TranscriptionFailure.unreadableRecording.standing
        == Standing(
          title: "Transcription failed",
          explanation: "This recording's format isn't supported."))
    #expect(
      TranscriptionFailure.modelUnavailable.standing
        == Standing(
          title: "Transcription failed",
          explanation: "The speech model couldn't be loaded."))
    #expect(
      TranscriptionFailure.interrupted.standing
        == Standing(
          title: "Transcription was interrupted",
          explanation: "Open Tamlil to transcribe this recording."))
  }

  /// Guard the one sentence that a page tells in two parts against being told in other
  /// words in Shortcuts.
  @Test func tellsAnInterruptionInTheSentenceUsedElsewhere() {
    let sentence = "Transcription was interrupted. Open Tamlil to transcribe this recording."

    #expect(TranscriptionFailure.interrupted.message == sentence)
    #expect(TranscriptionFailure.interrupted.standing.spokenText() == sentence)
  }

  /// Guard that nothing stands in the way of a Transcript.
  @Test func saysNothingOnceThereIsATranscript() {
    #expect(Entry.State.finished.standing == nil)
  }

  /// Guard what VoiceOver says as the page opens, which has how far a running one is.
  @Test func isSpokenInOneGo() {
    let running = Standing(title: "Transcribing…", explanation: "You can leave.")
    let waiting = Standing(title: "Waiting its turn", explanation: "You can leave.")

    #expect(running.spokenText(progress: 0.42) == "Transcribing… 42%. You can leave.")
    #expect(running.spokenText() == "Transcribing… You can leave.")
    #expect(waiting.spokenText() == "Waiting its turn. You can leave.")
  }

  /// Guard the percentage that is said of any Transcription, whether or not an Entry has
  /// it: it never says 100% of one that is not finished.
  @Test func writesHowFarATranscriptionIs() {
    #expect(percentageText(0) == "0%")
    #expect(percentageText(0.424) == "42%")
    #expect(percentageText(1) == "99%")
  }
}
