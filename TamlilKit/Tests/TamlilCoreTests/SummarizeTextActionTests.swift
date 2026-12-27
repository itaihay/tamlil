import Foundation
import TamlilCore
import Testing
import os

/// Stand in for the network, which has Wi-Fi, and note whether anything is asked of it.
private final class WatchedSource: ModelSource, Sendable {
  private let asked = OSAllocatedUnfairLock(initialState: false)

  var wasAsked: Bool { asked.withLock { $0 } }

  func bytes(at address: URL, from offset: Int64) -> AsyncThrowingStream<Data, any Error> {
    asked.withLock { $0 = true }
    return AsyncThrowingStream { $0.finish() }
  }

  func isOnWiFi() -> AsyncStream<Bool> {
    asked.withLock { $0 = true }
    return AsyncStream { $0.yield(true) }
  }
}

/// Specify what the **Summarize Text** Action hands back to a shortcut, reports while it
/// works, and fails with.
///
/// The tests run one after another for the reason `TranscriberTests` gives.
@MainActor
@Suite(.serialized) final class SummarizeTextActionTests {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  deinit { try? FileManager.default.removeItem(at: root) }

  /// Pin a model whose one file cannot be had, or one of no files, which is there as soon
  /// as it is asked for.
  private func pin(commit: String = "1", empty: Bool = false) -> PinnedModel {
    PinnedModel(
      id: ModelID(repository: "owner/writer", commit: commit, variant: "q4"),
      files: empty ? [] : [PinnedModel.File(path: "weights.gguf", size: 10, sha256: "")])
  }

  /// Offer `model`, with `writer` to write with it, as the app does when a shortcut launches
  /// it: no screen calls `start()`.
  private func models(
    _ model: PinnedModel, writing writer: FakeWriter = FakeWriter(writing: "סיכום"),
    from source: WatchedSource = WatchedSource()
  ) -> SummaryModels {
    SummaryModels(
      [model], in: { _ in root.appending(path: "Models") }, from: source,
      settings: freshSettings(), freeSpace: { nil }, isAtWork: { _ in false },
      writer: { _ in writer })
  }

  /// Put a model on the phone in an earlier run of the app.
  private func putModelOnThePhone() async throws {
    let earlier = models(pin(empty: true)).chosen
    earlier.start()
    earlier.download()
    try await wait { earlier.state == .done }
  }

  /// Make an Action whose model is on the phone, with a Line of its own unless given one.
  private func action(
    writing writer: FakeWriter, in line: Line<FakeRecognizer>? = nil
  ) async throws -> SummarizeTextAction<FakeRecognizer> {
    try await putModelOnThePhone()
    let models = models(pin(empty: true), writing: writer)
    return SummarizeTextAction(
      line: line ?? Line { Transcriber(recognizer: FakeRecognizer()) },
      writer: { models.writer })
  }

  /// Wait until `isSo`, or give up.
  private func wait(
    _ location: SourceLocation = #_sourceLocation, until isSo: () -> Bool
  ) async throws {
    for _ in 0..<400 {
      if isSo() { return }
      try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("It never came about.", sourceLocation: location)
  }

  // MARK: What it returns

  /// Guard text from anywhere, and what a shortcut receives for it: the words of the
  /// Summary, as Copy and Share give them, without the marks only Tamlil shows as headings.
  @Test func returnsTheSummaryOfAnyTextAsPlainText() async throws {
    let writer = FakeWriter(writing: "## תקציר\nנקבע מועד לכנס.\n## משימות\n* דנה: להזמין אולם.\n")

    let summary = try await action(writing: writer)
      .summary(of: "דיברנו על הכנס", description: nil)

    #expect(summary == "תקציר\nנקבע מועד לכנס.\n\nמשימות\n- דנה: להזמין אולם.")
    #expect(writer.requests.map(\.text) == ["דיברנו על הכנס"])
    #expect(writer.requests.map(\.template) == [.current])
  }

  /// Guard the optional description: it reaches the writer, and an empty or blank one is
  /// none.
  @Test(arguments: [(" פגישת תקציב\n", "פגישת תקציב"), ("", nil), (" \n", nil), (nil, nil)])
  func passesOnWhatTheTextIs(_ description: String?, _ passedOn: String?) async throws {
    let writer = FakeWriter(writing: "סיכום")

    let summary = try await action(writing: writer)
      .summary(of: "דיברנו", description: description)

    #expect(summary == "סיכום")
    #expect(writer.requests.map(\.description) == [passedOn])
  }

  // MARK: Why it fails

  /// Guard text with nothing in it: the shortcut is told so, and nothing is written.
  @Test(arguments: ["", " \n\t"])
  func failsWhenThereIsNoText(_ text: String) async throws {
    let writer = FakeWriter(writing: "סיכום")
    let action = try await action(writing: writer)

    await #expect(throws: SummaryFailure.noText) {
      try await action.summary(of: text, description: "פגישה")
    }
    #expect(writer.requests.isEmpty)
    #expect(SummaryFailure.noText.message == "There is no text to summarize.")
  }

  /// Guard a phone without the model, though there is a writer: the message names the fix,
  /// and nothing is fetched, also where the person agreed to the download and it has yet to
  /// finish.
  @Test(arguments: [nil, false, true])
  func saysToOpenTamlilWhileTheModelIsMissing(_ isWanted: Bool?) async throws {
    if let isWanted {
      let earlier = models(pin()).chosen
      if isWanted { earlier.download() } else { earlier.refuse() }
    }
    let writer = FakeWriter(writing: "סיכום")
    let source = WatchedSource()
    let models = models(pin(), writing: writer, from: source)
    let before = models.chosen.state
    let action = SummarizeTextAction(
      line: Line { Transcriber(recognizer: FakeRecognizer()) }, writer: { models.writer })

    await #expect(throws: SummaryFailure.modelMissing) {
      try await action.summary(of: "דיברנו", description: nil)
    }

    #expect(
      SummaryFailure.modelMissing.message
        == "The summary model isn't on this iPhone. Open Tamlil to download it.")
    #expect(writer.requests.isEmpty)
    #expect(models.chosen.state == before)
    #expect(!source.wasAsked)
  }

  /// Guard an update of the app that pins another version of the model: the one that is on
  /// the phone is used until that has arrived.
  @Test func usesTheModelThatIsThereWhileTheNextIsMissing() async throws {
    try await putModelOnThePhone()
    let updated = models(pin(commit: "2"))
    #expect(updated.chosen.state != .done)

    let summary = try await SummarizeTextAction(
      line: Line { Transcriber(recognizer: FakeRecognizer()) }, writer: { updated.writer }
    ).summary(of: "דיברנו", description: nil)

    #expect(summary == "סיכום")
  }

  /// Guard a writer that fails or writes nothing: a shortcut never goes on with an empty
  /// Summary.
  @Test(arguments: [nil, "", " \n", "##\n"])
  func failsWhenNothingIsWritten(_ script: String?) async throws {
    let action = try await action(writing: FakeWriter(writing: script))

    await #expect(throws: SummaryFailure.notWritten) {
      try await action.summary(of: "דיברנו", description: nil)
    }
  }

  /// Guard a stopped shortcut: the writing stops, and nothing is said to have failed.
  @Test func stopsWritingWhenTheShortcutIsStopped() async throws {
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let action = try await action(writing: writer)
    let run = Task { try await action.summary(of: "דיברנו", description: nil) }
    for await _ in writer.held { break }

    run.cancel()

    await #expect(throws: CancellationError.self) { try await run.value }
    try await wait { writer.cancellations == 1 }
  }

  // MARK: Progress

  /// Guard what ADR 0001 rests on: the Action says how far it is throughout, since the
  /// system withdraws a long-running intent that has gone quiet.
  @Test func reportsProgressWhileTheSummaryIsMade() async throws {
    let writer = FakeWriter(
      writing: "סיכום", reporting: [0.25, 0.5, 1].map { WriterUpdate(fractionRead: $0) })
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await action(writing: writer).summary(of: "דיברנו", description: nil) { fraction in
      reported.withLock { $0.append(fraction) }
    }

    // Reading is four fifths of the work.
    #expect(reported.withLock { $0 } == [0.2, 0.4, 0.8])
  }

  // MARK: Waiting its turn

  /// Write a Recording of three Blocks into the folder of the test.
  private func recording() throws -> URL {
    let written = try writeRecording(
      channels: [[Float](repeating: 0.1, count: 48_000)], sampleRate: 16_000)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let file = root.appending(path: written.lastPathComponent)
    try FileManager.default.moveItem(at: written, to: file)
    return file
  }

  /// Guard an Action that is run while Tamlil is transcribing: it waits, goes before what was
  /// waiting already, and succeeds, and the Transcription is left alone.
  @Test func waitsForTheTranscriptionThatIsRunning() async throws {
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = Line { Transcriber(recognizer: recognizer) }
    let writer = FakeWriter(writing: "סיכום")
    let action = try await action(writing: writer, in: line)
    let running = line.transcribe(try recording(), .atEnd, for: .screen)
    for await _ in recognizer.firstBlockHeld { break }
    let waiting = line.summarize(
      SummaryRequest(text: "ראשון", template: .current), with: writer, .atEnd, for: .screen)

    let run = Task { try await action.summary(of: "שני", description: nil) }
    try await wait { line.underwayCount == 3 }
    #expect(writer.requests.isEmpty)
    recognizer.letFirstBlockThrough()

    #expect(try await run.value == "סיכום")
    #expect(await waiting.ending == .finished("סיכום"))
    #expect(writer.requests.map(\.text) == ["שני", "ראשון"])
    guard case .finished = await running.ending else {
      Issue.record("The Transcription that was running did not finish.")
      return
    }
  }

  /// Guard a shortcut that is stopped while it waits: it ends at once, and nothing is ever
  /// written for it.
  @Test func leavesTheLineWhenTheShortcutIsStoppedWhileItWaits() async throws {
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = Line { Transcriber(recognizer: recognizer) }
    let writer = FakeWriter(writing: "סיכום")
    let action = try await action(writing: writer, in: line)
    let running = line.transcribe(try recording(), .atEnd, for: .screen)
    for await _ in recognizer.firstBlockHeld { break }
    let run = Task { try await action.summary(of: "דיברנו", description: nil) }
    try await wait { line.underwayCount == 2 }

    run.cancel()

    await #expect(throws: CancellationError.self) { try await run.value }
    recognizer.letFirstBlockThrough()
    _ = await running.ending
    // Its turn comes only after that of whatever is left of the run.
    _ = await line.transcribe(URL(filePath: "/missing.m4a"), .atEnd, for: .screen).ending
    #expect(writer.requests.isEmpty)
  }

  /// Guard the wait, in which nothing of the Action's own gets further: the system still
  /// hears from it each time the Transcription ahead of it does, and never that it has gone
  /// back once its own turn comes.
  @Test func reportsProgressWhileItWaits() async throws {
    let recognizer = FakeRecognizer(holdingFirstBlock: true, holdingSecondBlock: true)
    let line = Line { Transcriber(recognizer: recognizer) }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [0, 0.5, 1].map { WriterUpdate(fractionRead: $0) })
    let action = try await action(writing: writer, in: line)
    // For a shortcut too, since a screen may skip reports.
    _ = line.transcribe(try recording(), .atEnd, for: .shortcut)
    for await _ in recognizer.firstBlockHeld { break }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])
    let run = Task {
      try await action.summary(of: "דיברנו", description: nil) { fraction in
        reported.withLock { $0.append(fraction) }
      }
    }
    try await wait { line.underwayCount == 2 }

    recognizer.letFirstBlockThrough()
    try await wait { reported.withLock { $0.count } == 1 }
    #expect(writer.requests.isEmpty)
    recognizer.letSecondBlockThrough()
    _ = try await run.value

    let fractions = reported.withLock { $0 }
    #expect(fractions.count == 6)
    #expect(fractions == fractions.sorted())
    #expect(Set(fractions.prefix(3)).count == 3)
    #expect(fractions.allSatisfy { $0 > 0 && $0 < 1 })
  }

  /// Guard an Action that others go ahead of: each of them moves it on, and none back.
  @Test func reportsProgressWhileSeveralGoAheadOfIt() async throws {
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = Line { Transcriber(recognizer: recognizer) }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [0.5, 1].map { WriterUpdate(fractionRead: $0) })
    let action = try await action(writing: writer, in: line)
    // For a shortcut too, since a screen may skip reports.
    _ = line.transcribe(try recording(), .atEnd, for: .shortcut)
    for await _ in recognizer.firstBlockHeld { break }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])
    let run = Task {
      try await action.summary(of: "ראשון", description: nil) { fraction in
        reported.withLock { $0.append(fraction) }
      }
    }
    try await wait { line.underwayCount == 2 }
    let later = Task { try await action.summary(of: "שני", description: nil) }
    try await wait { line.underwayCount == 3 }

    recognizer.letFirstBlockThrough()
    _ = try await later.value
    _ = try await run.value

    #expect(writer.requests.map(\.text) == ["שני", "ראשון"])
    let fractions = reported.withLock { $0 }
    // Three Blocks, and two reports of each Summary.
    #expect(fractions.count == 7)
    #expect(fractions == Set(fractions).sorted())
    #expect(fractions.allSatisfy { $0 < 1 })
  }

  /// Guard pieces of work that are each first heard of as far on as the last one got: every
  /// one still moves the Action on.
  @Test func reportsProgressBehindSeveralThatReportOnceEach() async throws {
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = Line { Transcriber(recognizer: recognizer) }
    let writer = FakeWriter(writing: "סיכום", reporting: [WriterUpdate(fractionRead: 1)])
    let action = try await action(writing: writer, in: line)
    // For a shortcut too, since a screen may skip reports.
    _ = line.transcribe(try recording(), .atEnd, for: .shortcut)
    for await _ in recognizer.firstBlockHeld { break }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])
    let run = Task {
      try await action.summary(of: "אחרון", description: nil) { fraction in
        reported.withLock { $0.append(fraction) }
      }
    }
    try await wait { line.underwayCount == 2 }
    for _ in 0..<5 {
      _ = line.summarize(
        SummaryRequest(text: "לפניו", template: .current), with: writer, .next, for: .shortcut)
    }

    recognizer.letFirstBlockThrough()
    _ = try await run.value

    let fractions = reported.withLock { $0 }
    // Three Blocks, and one report of each Summary.
    #expect(fractions.count == 9)
    #expect(fractions == Set(fractions).sorted())
    #expect(fractions.allSatisfy { $0 < 1 })
  }

  // MARK: With the rest of Tamlil

  /// Guard one shortcut that turns a Recording into a Summary: the text the first Action
  /// returns is what the second one summarizes. Neither leaves anything in the Library.
  @Test func summarizesWhatTheOtherActionTranscribed() async throws {
    let line = Line {
      Transcriber(
        recognizer: FakeRecognizer(hearing: [Segment(start: 0.5, end: 1, text: "בוקר טוב")]))
    }
    let writer = FakeWriter(writing: "ברכת בוקר.")
    let library = Library(
      directory: root.appending(path: "Library"),
      model: ModelID(repository: "owner/model", commit: "1", variant: "int8"), line: line,
      writer: { writer })

    let transcript = try await TranscribeRecordingAction(line: line)
      .text(of: try recording(), includingTimestamps: true)
    let summary = try await action(writing: writer, in: line)
      .summary(of: transcript, description: nil)

    #expect(summary == "ברכת בוקר.")
    #expect(writer.requests.map(\.text) == ["[0:00] בוקר טוב"])
    #expect(library.isEmpty)
  }
}
