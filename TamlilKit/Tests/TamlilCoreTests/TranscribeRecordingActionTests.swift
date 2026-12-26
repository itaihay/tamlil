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
  /// Make an Action with a Line of its own.
  private func action(
    hearing recognizer: FakeRecognizer
  ) async -> TranscribeRecordingAction<FakeRecognizer> {
    await TranscribeRecordingAction(line: Line { Transcriber(recognizer: recognizer) })
  }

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

    let text = try await action(hearing: recognizer)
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

    let text = try await action(hearing: recognizer)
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

    _ = try await action(hearing: FakeRecognizer())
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

    let text = try await action(hearing: FakeRecognizer())
      .text(of: recording, includingTimestamps: true)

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
      try await action(hearing: FakeRecognizer())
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
      try await action(hearing: recognizer)
        .text(of: recording, includingTimestamps: true)
    }

    await #expect(throws: CancellationError.self) { try await action.value }
    #expect(recognizer.acceptedBlocks.count == 1)
    #expect(!recognizer.requests.contains(.finish))
  }

  /// Guard a speech model that cannot be loaded: the shortcut fails with the
  /// sentence for that, and does not blame the Recording.
  @Test func failsWithTheModelMessageWhenTheSpeechModelCannotBeLoaded() async throws {
    let line = await Line<FakeRecognizer> { throw CocoaError(.fileNoSuchFile) }

    await #expect(throws: TranscriptionFailure.modelUnavailable) {
      try await TranscribeRecordingAction(line: line)
        .text(of: URL(filePath: "/recording.m4a"), includingTimestamps: true)
    }
  }

  /// Guard the one Line the Action and the app's screens share: the Action is next
  /// after the Transcription that is running, ahead of those that are waiting.
  @Test func goesNextInTheLine() async throws {
    let recordings = try [0.1, 0.2, 0.3].map { level in
      try writeRecording(
        channels: [[Float](repeating: level, count: 8_000)], sampleRate: 16_000)
    }
    defer { for recording in recordings { try? FileManager.default.removeItem(at: recording) } }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = await Line { Transcriber(recognizer: recognizer) }

    _ = await line.transcribe(recordings[0], .atEnd, for: .screen)
    for await _ in recognizer.firstBlockHeld { break }
    let waiting = await line.transcribe(recordings[1], .atEnd, for: .screen)
    let action = Task {
      try await TranscribeRecordingAction(line: line)
        .text(of: recordings[2], includingTimestamps: true)
    }
    // Long enough for the Action to have asked.
    try await Task.sleep(for: .milliseconds(100))
    recognizer.letFirstBlockThrough()
    _ = try await action.value
    _ = await waiting.ending

    let heard = recognizer.acceptedBlocks.compactMap(\.samples.first).filter { $0 != 0 }
    #expect(heard == [0.1, 0.3, 0.2])
  }
}
