import Foundation
import TamlilCore
import Testing
import os

/// Specify what the **Summarize Text** Action hands back to a shortcut, reports while it
/// works, and fails with.
@Suite(.serialized) struct SummarizeTextActionTests {
  /// Make an Action with a Line of its own.
  private func action(
    writing writer: FakeWriter?
  ) async -> SummarizeTextAction<FakeRecognizer> {
    await SummarizeTextAction(line: Line { Transcriber(recognizer: FakeRecognizer()) }) { writer }
  }

  /// Guard what a shortcut receives: the words of the Summary, without the marks that only
  /// Tamlil's own screen turns into headings.
  @Test func returnsTheSummaryAsText() async throws {
    let writer = FakeWriter(writing: "## תקציר\nנקבע מועד לכנס.\n## משימות\n- דנה: להזמין אולם.\n")

    let text = try await action(writing: writer).summary(of: "דיברנו על הכנס", description: nil)

    #expect(text == "תקציר\nנקבע מועד לכנס.\n\nמשימות\n- דנה: להזמין אולם.")
    #expect(writer.requests == [SummaryRequest(text: "דיברנו על הכנס", template: .current)])
  }

  /// Guard the optional description: it reaches the writer, and a blank one is none.
  @Test(arguments: [(" פגישת תקציב ", "פגישת תקציב"), ("  ", nil), (nil, nil)])
  func passesOnWhatTheTextIs(_ description: String?, _ given: String?) async throws {
    let writer = FakeWriter(writing: "סיכום")

    _ = try await action(writing: writer).summary(of: "דיברנו", description: description)

    #expect(writer.requests.map(\.description) == [given])
  }

  /// Guard text with nothing in it: the shortcut is told, and nothing is asked of the
  /// writer.
  @Test(arguments: ["", " \n\t"])
  func failsWhenThereIsNoText(_ text: String) async throws {
    let writer = FakeWriter(writing: "סיכום")

    await #expect(throws: SummaryFailure.noText) {
      try await action(writing: writer).summary(of: text, description: "פגישה")
    }
    #expect(writer.requests.isEmpty)
  }

  /// Guard a phone without the model: the message names what to do about it.
  @Test func saysToOpenTamlilWhenTheModelIsMissing() async throws {
    await #expect(throws: SummaryFailure.modelMissing) {
      try await action(writing: nil).summary(of: "דיברנו", description: nil)
    }
    #expect(SummaryFailure.modelMissing.message.contains("Open Tamlil"))
  }

  /// Guard a writer that fails.
  @Test func failsWhenTheSummaryCannotBeWritten() async throws {
    await #expect(throws: SummaryFailure.notWritten) {
      try await action(writing: FakeWriter(writing: nil)).summary(of: "דיברנו", description: nil)
    }
  }

  /// Guard what ADR 0001 rests on: the Action says how far it is throughout.
  @Test func reportsProgressThroughout() async throws {
    let writer = FakeWriter(
      writing: "סיכום",
      reporting: [0.25, 0.5, 1].map { WriterUpdate(fractionRead: $0) })
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await action(writing: writer).summary(of: "דיברנו", description: nil) { fraction in
      reported.withLock { $0.append(fraction) }
    }

    #expect(reported.withLock { $0 } == [0.2, 0.4, 0.8])
  }

  /// Guard a stopped shortcut: the writing stops, and it is no failure.
  @Test func stopsWritingWhenTheShortcutIsStopped() async throws {
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let action = await action(writing: writer)
    let run = Task { try await action.summary(of: "דיברנו", description: nil) }
    for await _ in writer.held { break }

    run.cancel()

    await #expect(throws: CancellationError.self) { try await run.value }
    #expect(writer.cancellations == 1)
  }

  /// Guard an Action that is run while Tamlil is transcribing: it waits, goes before what
  /// was waiting already, and succeeds.
  @Test func waitsForTheTranscriptionThatIsRunning() async throws {
    let recording = try writeRecording(
      channels: [[Float](repeating: 0.1, count: 8_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = await Line { Transcriber(recognizer: recognizer) }
    let writer = FakeWriter(writing: "סיכום")
    let running = await line.transcribe(recording, .atEnd, for: .screen)
    for await _ in recognizer.firstBlockHeld { break }
    _ = await line.summarize(
      SummaryRequest(text: "ראשון", template: .current), with: writer, .atEnd, for: .screen)

    let action = Task {
      try await SummarizeTextAction(line: line) { writer }.summary(of: "שני", description: nil)
    }
    // Long enough for the Action to have asked.
    try await Task.sleep(for: .milliseconds(100))
    #expect(writer.requests.isEmpty)
    recognizer.letFirstBlockThrough()

    #expect(try await action.value == "סיכום")
    #expect(writer.requests.first?.text == "שני")
    guard case .finished = await running.ending else {
      Issue.record("The Transcription that was running did not finish.")
      return
    }
  }
}
