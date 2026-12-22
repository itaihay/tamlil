import AppIntents
import Foundation
import Testing

@testable import Tamlil
import TamlilCore
import TamlilEngine

/// Specify how the **Transcribe Recording** Action presents itself to
/// Shortcuts, since nothing but the declaration decides that.
///
/// What the Action then does is specified in `TamlilCore`, against a fake
/// recognizer and without an intent runtime.
@Suite struct TranscribeRecordingIntentTests {
  /// Guard the name a shortcut finds the Action under.
  @Test func isOfferedToShortcutsAsTranscribeRecording() {
    #expect(String(localized: TranscribeRecordingIntent.title) == "Transcribe Recording")
  }

  /// Guard that the app stays in the background: a shortcut gets its text
  /// without Tamlil opening.
  @Test func runsInTheBackgroundWithoutOpeningTheApp() {
    #expect(TranscribeRecordingIntent.supportedModes == .background)
    #expect(!TranscribeRecordingIntent.openAppWhenRun)
  }

  /// Guard the one queue: the Action runs in the app's own process, which is
  /// what lets it and the screen share a transcriber.
  @Test func runsInTheAppsOwnProcess() {
    #expect(TranscribeRecordingIntent.allowedExecutionTargets == .main)
  }

  /// Guard the switch's default: timestamps are included unless the person
  /// turns them off.
  @Test func includesTimestampsUnlessTheSwitchIsTurnedOff() {
    #expect(TranscribeRecordingIntent().includeTimestamps)
  }

  /// Guard that a failed Action says why in the words Shortcuts shows, and
  /// not in the name of an error case.
  @Test(arguments: TranscriptionFailure.allCases)
  func tellsShortcutsWhyItFailed(_ failure: TranscriptionFailure) {
    #expect(String(localized: failure.localizedStringResource) == failure.message)
  }

  /// Guard a run the system ended: the person is told that the Recording is
  /// still untranscribed, whatever the framework threw on ending it, since
  /// the error alone cannot be told from an unreadable Recording.
  @Test(arguments: [CancellationError() as any Error, CocoaError(.userCancelled)])
  func reportsAnInterruptionForARunTheSystemEnded(_ error: any Error) {
    let failure = TranscribeRecordingIntent.failure(for: error, endedBy: .timeout)

    #expect(failure as? TranscriptionFailure == .interrupted)
  }

  /// Guard a shortcut the person stopped: that is their own doing, so the
  /// Action merely ends, with nothing said about it.
  @Test func saysNothingOfAShortcutThePersonStopped() {
    let failure = TranscribeRecordingIntent.failure(
      for: CancellationError(), endedBy: .userCancelled)

    #expect(failure is CancellationError)
  }

  /// Guard a cancellation the system has yet to give a reason for: silence
  /// is not an interruption, or every stopped shortcut would report one.
  @Test func saysNothingOfACancellationNoReasonHasBeenRecordedFor() {
    let failure = TranscribeRecordingIntent.failure(for: CancellationError(), endedBy: nil)

    #expect(failure is CancellationError)
  }

  /// Guard a failure the Action already named: it reaches Shortcuts as it
  /// is, rather than being blamed on the Recording.
  @Test func passesOnAFailureTheActionAlreadyNamed() {
    let failure = TranscribeRecordingIntent.failure(
      for: TranscriptionFailure.modelUnavailable, endedBy: nil)

    #expect(failure as? TranscriptionFailure == .modelUnavailable)
  }

  /// Guard everything else: once the run was not ended and the Action named
  /// nothing, all that is left to have failed is reaching the audio.
  @Test func blamesTheRecordingForAnythingElse() {
    let failure = TranscribeRecordingIntent.failure(
      for: CocoaError(.fileReadUnknown), endedBy: nil)

    #expect(failure as? TranscriptionFailure == .unreadableRecording)
  }
}

/// Specify that the app's screen and its Action transcribe through one
/// transcriber, which is what keeps their Transcriptions from running at the
/// same time.
///
/// These tests need the model files: run `scripts/fetch-model.sh` first.
@Suite struct SharedTranscriberTests {
  /// Guard the sharing itself: every ask yields the very same transcriber,
  /// the one the screen is handed.
  @MainActor @Test func handsOutTheOneTranscriberTheScreenAlsoUses() async throws {
    let first = try await SharedTranscriber.transcriber()
    let second = try await SharedTranscriber.transcriber()

    #expect(first === second)
    #expect(first === SharedTranscriber.loader.model)
  }
}
