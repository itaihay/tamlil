import Foundation
import Testing
import os

import TamlilCore

/// Specify what the **Transcribe Recording** Action hands back to a
/// shortcut, reports while it works, and fails with.
///
/// The tests run one after another for the reason `TranscriberTests` gives:
/// some stall a thread of the concurrency pool inside the fake recognizer.
@Suite(.serialized) struct TranscribeRecordingActionTests {
  /// Guard what a shortcut receives by default: one line per Segment, each
  /// led by the time at which it starts.
  @Test func returnsOneTimestampedLinePerSegment() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(hearing: [
      Segment(start: 0.5, end: 1, text: "בוקר טוב"),
      Segment(start: 1.5, end: 2, text: "מה שלומך?"),
    ])

    let text = try await TranscribeRecordingAction(transcriber: Transcriber(recognizer: recognizer))
      .text(of: recording, includingTimestamps: true)

    #expect(text == "[0:00] בוקר טוב\n[0:01] מה שלומך?")
  }

  /// Guard the switch turned off: the same lines, without the prefix.
  @Test func returnsTheSameLinesWithoutAPrefixWhenTimestampsAreNotWanted() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(hearing: [
      Segment(start: 0.5, end: 1, text: "בוקר טוב"),
      Segment(start: 1.5, end: 2, text: "מה שלומך?"),
    ])

    let text = try await TranscribeRecordingAction(transcriber: Transcriber(recognizer: recognizer))
      .text(of: recording, includingTimestamps: false)

    #expect(text == "בוקר טוב\nמה שלומך?")
  }

  /// Guard what ADR 0001 rests on: the Action reports how far it has got
  /// throughout, not once at the end, so the system does not withdraw a
  /// long-running intent that has gone quiet.
  @Test func reportsProgressThroughoutTheRecordingEndingAtTheWhole() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await TranscribeRecordingAction(transcriber: Transcriber(recognizer: FakeRecognizer()))
      .text(of: recording, includingTimestamps: true) { fraction in
        reported.withLock { $0.append(fraction) }
      }

    #expect(reported.withLock { $0 } == [0.4, 0.8, 1])
  }

  /// Guard a Recording with no speech in it: the Action succeeds and hands
  /// the shortcut empty text, rather than failing.
  @Test func returnsEmptyTextWhenNoSpeechIsHeard() async throws {
    let recording = try writeRecording(
      channels: [[Float](repeating: 0, count: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }

    let text = try await TranscribeRecordingAction(
      transcriber: Transcriber(recognizer: FakeRecognizer())
    ).text(of: recording, includingTimestamps: true)

    #expect(text.isEmpty)
  }

  /// Guard an unreadable Recording: the Action fails with the sentence the
  /// shortcut shows, not with whatever the audio layer happened to throw.
  @Test func failsWithTheUnsupportedFormatMessageWhenTheRecordingCannotBeRead() async throws {
    let recording = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
    try Data("not audio".utf8).write(to: recording)
    defer { try? FileManager.default.removeItem(at: recording) }

    await #expect(throws: TranscriptionFailure.unreadableRecording) {
      try await TranscribeRecordingAction(transcriber: Transcriber(recognizer: FakeRecognizer()))
        .text(of: recording, includingTimestamps: true)
    }
    #expect(
      TranscriptionFailure.unreadableRecording.message
        == "This recording's format isn't supported.")
  }

  /// Guard a stopped shortcut: the Transcription is cancelled and stays a
  /// cancellation, rather than being reported as an unreadable Recording.
  @Test func cancelsTheTranscriptionWithoutFailingItWhenTheShortcutIsStopped() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 3, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(
      hearing: [Segment(start: 0, end: 1, text: "בוקר")], cancellingAfter: 1)

    let action = Task {
      try await TranscribeRecordingAction(transcriber: Transcriber(recognizer: recognizer))
        .text(of: recording, includingTimestamps: true)
    }

    await #expect(throws: CancellationError.self) { try await action.value }
    #expect(recognizer.acceptedBlocks.count == 1)
    #expect(!recognizer.requests.contains(.finish))
  }

  /// Guard the one queue the Action and the app's screen share: a
  /// Transcription asked of the transcriber they both hold waits for the one
  /// already running, instead of decoding alongside it.
  @Test func waitsForATranscriptionAlreadyRunningOnTheSharedTranscriber() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 0.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let transcriber = Transcriber(recognizer: recognizer)

    // The screen's Transcription first, then the Action's on the same
    // transcriber while that one is still inside its first Block.
    let screen = Task { try await transcriber.transcribe(recording) }
    for await _ in recognizer.firstBlockHeld { break }
    let action = Task {
      try await TranscribeRecordingAction(transcriber: transcriber)
        .text(of: recording, includingTimestamps: true)
    }
    // Long enough for the Action's Transcription to start, were it free to.
    try await Task.sleep(for: .milliseconds(100))
    recognizer.letFirstBlockThrough()
    _ = try await (screen.value, action.value)

    let boundaries = recognizer.requests.filter { $0 == .start || $0 == .finish }
    #expect(boundaries == [.start, .finish, .start, .finish])
  }
}
