import Foundation
import Testing
import os

@testable import TamlilCore

/// Specify how the Line runs the Transcriptions it is asked for.
///
/// The tests run one after another for the reason `TranscriberTests` gives: some
/// stall a thread of the concurrency pool inside the fake recognizer.
@MainActor
@Suite(.serialized) struct LineTests {
  /// A directory for the Recordings of one test.
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  private let scheduler = FakeScheduler()

  private let segments = [Segment(start: 0.1, end: 0.2, text: "בוקר טוב")]

  private func removeRoot() { try? FileManager.default.removeItem(at: root) }

  private func makeLine(hearing recognizer: FakeRecognizer) -> Line<FakeRecognizer> {
    Line(scheduler: scheduler) { Transcriber(recognizer: recognizer) }
  }

  /// Write a Recording whose every sample is `level`, so that a test can tell which
  /// one the recognizer heard.
  private func recording(_ level: Float, seconds: Double = 0.5) throws -> URL {
    let written = try writeRecording(
      channels: [[Float](repeating: level, count: Int(seconds * 16_000))], sampleRate: 16_000)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let file = root.appending(path: written.lastPathComponent)
    try FileManager.default.moveItem(at: written, to: file)
    return file
  }

  /// Return the levels of the Recordings `recognizer` heard, in order.
  private func levelsHeard(by recognizer: FakeRecognizer) -> [Float] {
    recognizer.acceptedBlocks.compactMap(\.samples.first).filter { $0 != 0 }
  }

  private func waitUntilHeld(_ recognizer: FakeRecognizer) async {
    for await _ in recognizer.firstBlockHeld { break }
  }

  // MARK: Taking turns

  /// Guard the order: one at a time, those put next ahead of the others and the
  /// latest of them first, without stopping the one that is running.
  @Test func runsOneAtATimeInTheOrderAskedFor() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)

    _ = line.transcribe(try recording(0.1), .atEnd, for: .screen)
    await waitUntilHeld(recognizer)
    _ = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    let last = line.transcribe(try recording(0.3), .atEnd, for: .screen)
    _ = line.transcribe(try recording(0.4), .next, for: .screen)
    _ = line.transcribe(try recording(0.5), .next, for: .shortcut)
    // Long enough for a second one to start, were it free to.
    try await Task.sleep(for: .milliseconds(100))
    #expect(levelsHeard(by: recognizer) == [0.1])
    recognizer.letFirstBlockThrough()
    _ = await last.ending

    #expect(levelsHeard(by: recognizer) == [0.1, 0.5, 0.4, 0.2, 0.3])
    let boundaries = recognizer.requests.filter { $0 == .start || $0 == .finish }
    #expect(boundaries == Array(repeating: [.start, .finish], count: 5).flatMap { $0 })
  }

  /// Guard the moment a turn comes, which the Library records on disk: not while
  /// another is running, and before anything of the Recording is heard.
  @Test func saysWhenATurnHasComeBeforeTheRecordingIsRead() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    _ = line.transcribe(try recording(0.1), .atEnd, for: .shortcut)
    let second = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    var heardAtStart: [Float]?
    second.onStart = { heardAtStart = levelsHeard(by: recognizer) }
    await waitUntilHeld(recognizer)
    #expect(heardAtStart == nil)

    recognizer.letFirstBlockThrough()
    _ = await second.ending

    #expect(heardAtStart == [0.1])
  }

  /// Guard a turn that is declined when it comes.
  @Test func readsNothingOfATranscriptionCancelledAsItsTurnComes() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer()
    let line = makeLine(hearing: recognizer)
    let first = line.transcribe(try recording(0.1), .atEnd, for: .screen)
    first.onStart = { [unowned first] in first.cancel() }
    let second = line.transcribe(try recording(0.2), .atEnd, for: .screen)

    #expect(await first.ending == .cancelled)
    #expect(await second.ending == .finished(Transcribed(Transcript(segments: []))))
    #expect(levelsHeard(by: recognizer) == [0.2])
  }

  /// Guard the count of what is underway, from the instant something is asked for until it has
  /// ended, though the transcriber may still be at the last bit of it.
  @Test func countsWhatIsUnderwayFromBeingAskedUntilItEnds() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    #expect(line.underwayCount == 0)

    let first = line.transcribe(try recording(0.1), .atEnd, for: .shortcut)
    #expect(line.underwayCount == 1)
    await waitUntilHeld(recognizer)
    #expect(line.underwayCount == 1)
    let failing = line.transcribe(root.appending(path: "missing.m4a"), .atEnd, for: .screen)
    #expect(line.underwayCount == 2)

    // The recognizer is still at its Block.
    first.cancel()
    #expect(line.underwayCount == 1)
    recognizer.letFirstBlockThrough()
    _ = await failing.ending
    #expect(line.underwayCount == 0)
  }

  // MARK: Following

  /// Guard live text on a screen, up to the whole Transcript.
  @Test func deliversTheTextSoFarAndThenTheTranscript() async throws {
    defer { removeRoot() }
    let live = LiveText(segments: segments)
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [live], holdingSecondBlock: true)
    let line = makeLine(hearing: recognizer)

    let transcription = line.transcribe(try recording(0.1, seconds: 2), .atEnd, for: .screen)
    var updates = transcription.updates.makeAsyncIterator()
    #expect(await updates.next() == TranscriptionUpdate(fraction: 0.5, text: live))
    recognizer.letSecondBlockThrough()

    #expect(await transcription.ending == .finished(Transcribed(Transcript(segments: segments))))
    // Once it has ended, whoever asks again hears the same.
    #expect(await transcription.ending == .finished(Transcribed(Transcript(segments: segments))))
    while await updates.next() != nil {}
  }

  /// Guard a shortcut's Transcription: every Block is reported, and nobody pays for
  /// text that is not read.
  @Test func reportsEveryBlockToAShortcutWithoutAskingForText() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let line = makeLine(hearing: recognizer)

    let transcription = line.transcribe(try recording(0.1, seconds: 2.5), .next, for: .shortcut)
    // Read late, as by a follower that fell behind.
    _ = await transcription.ending
    var updates: [TranscriptionUpdate] = []
    for await update in transcription.updates { updates.append(update) }

    #expect(updates.map(\.fraction) == [0.4, 0.8, 1])
    #expect(updates.allSatisfy { $0.text == LiveText() })
    #expect(!recognizer.requests.contains(.liveText))
  }

  // MARK: Failing

  /// Guard those behind a Recording that fails, whether its audio cannot be read or
  /// the recognizer cannot start on it.
  @Test func movesOnAfterARecordingThatCannotBeTranscribed() async throws {
    defer { removeRoot() }
    let line = makeLine(hearing: FakeRecognizer(hearing: segments, failingFirstStream: true))

    let unreadable = line.transcribe(root.appending(path: "missing.m4a"), .atEnd, for: .screen)
    let unstarted = line.transcribe(try recording(0.1), .atEnd, for: .shortcut)
    let last = line.transcribe(try recording(0.2), .atEnd, for: .screen)

    #expect(await unreadable.ending == .failed(.unreadableRecording))
    #expect(await unstarted.ending == .failed(.unreadableRecording))
    #expect(await last.ending == .finished(Transcribed(Transcript(segments: segments))))
  }

  /// Guard a speech model that cannot be loaded: everything in the Line ends, the
  /// background is let go, and the model is asked for again only when it is needed.
  @Test func failsEverythingWithoutASpeechModel() async throws {
    var loads = 0
    let line = Line<FakeRecognizer>(scheduler: scheduler) {
      loads += 1
      throw CocoaError(.fileNoSuchFile)
    }
    #expect(loads == 0)
    let file = URL(filePath: "/recording.m4a")

    let first = line.transcribe(file, .atEnd, for: .screen)
    let second = line.transcribe(file, .atEnd, for: .shortcut)

    #expect(await first.ending == .failed(.modelUnavailable))
    #expect(await second.ending == .failed(.modelUnavailable))
    #expect(line.underwayCount == 0)
    #expect(scheduler.withdrawals == 1)
    #expect(loads == 1)

    #expect(await line.transcribe(file, .atEnd, for: .screen).ending == .failed(.modelUnavailable))
    #expect(loads == 2)
  }

  // MARK: Cancelling

  /// Guard Cancel on the one that is running: it has ended at once, but the next
  /// starts only when the Block in hand is done.
  @Test func cancelsTheRunningOneAtOnceAndMovesOn() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    let first = line.transcribe(try recording(0.1, seconds: 2), .atEnd, for: .screen)
    var endings: [TranscriptionEnding] = []
    first.onEnd = { endings.append($0) }
    let second = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    await waitUntilHeld(recognizer)

    first.cancel()
    #expect(endings == [.cancelled])
    #expect(await first.ending == .cancelled)
    try await Task.sleep(for: .milliseconds(100))
    #expect(levelsHeard(by: recognizer) == [0.1])
    recognizer.letFirstBlockThrough()

    #expect(await second.ending == .finished(Transcribed(Transcript(segments: segments))))
    #expect(levelsHeard(by: recognizer) == [0.1, 0.2])
    #expect(endings == [.cancelled])
  }

  /// Guard Cancel on one that is waiting, here behind a shortcut's: its turn is
  /// skipped, and the others are left alone.
  @Test func skipsATranscriptionCancelledWhileItWaits() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    let first = line.transcribe(try recording(0.1), .atEnd, for: .shortcut)
    await waitUntilHeld(recognizer)
    let second = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    let third = line.transcribe(try recording(0.3), .atEnd, for: .screen)

    second.cancel()
    #expect(await second.ending == .cancelled)
    recognizer.letFirstBlockThrough()

    #expect(await first.ending == .finished(Transcribed(Transcript(segments: []))))
    #expect(await third.ending == .finished(Transcribed(Transcript(segments: []))))
    #expect(levelsHeard(by: recognizer) == [0.1, 0.3])
  }

  /// Guard a closed screen and a stopped shortcut, which cancel by no longer waiting
  /// for the ending.
  @Test func cancelsWhenTheTaskAwaitingTheEndingIsCancelled() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    let transcription = line.transcribe(try recording(0.1, seconds: 2), .atEnd, for: .screen)
    await waitUntilHeld(recognizer)

    let screen = Task { await transcription.ending }
    screen.cancel()

    #expect(await screen.value == .cancelled)
    #expect(await transcription.ending == .cancelled)
    recognizer.letFirstBlockThrough()
    // Its turn comes only once the recognizer is done with the one that was cancelled.
    _ = await line.transcribe(root.appending(path: "missing.m4a"), .atEnd, for: .screen).ending
    #expect(recognizer.acceptedBlocks.count == 1)
  }

  // MARK: In the background

  /// Guard the one background task: asked for at once, it lasts until nothing on a
  /// screen needs it, and what has to be saved is saved before it is let go.
  @Test func holdsOneBackgroundTaskUntilNothingNeedsIt() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    _ = line.transcribe(try recording(0.1), .atEnd, for: .screen)
    #expect(scheduler.requests == 1)
    let task = scheduler.launch()
    let last = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    var completionsAtEnd: [Bool]?
    last.onEnd = { _ in completionsAtEnd = task.completions }
    await waitUntilHeld(recognizer)
    recognizer.letFirstBlockThrough()
    _ = await last.ending

    #expect(completionsAtEnd == [])
    #expect(task.completions == [true])
    #expect(scheduler.requests == 1)
  }

  /// Guard a shortcut's Transcription, which asks for no background task but whose
  /// progress keeps that of one waiting behind it from looking stuck.
  @Test func countsAShortcutsProgressWithoutAskingForATask() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingSecondBlock: true)
    let line = makeLine(hearing: recognizer)
    let shortcut = line.transcribe(try recording(0.1, seconds: 2), .next, for: .shortcut)
    #expect(scheduler.requests == 0)
    let waiting = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    let task = scheduler.launch()
    for await _ in shortcut.updates { break }

    #expect(task.progress.completedUnitCount > 0)
    recognizer.letSecondBlockThrough()
    _ = await shortcut.ending
    #expect(task.completions.isEmpty)
    _ = await waiting.ending
    #expect(task.completions == [true])
  }

  /// Guard a task that the system ended: only the one running is interrupted, and
  /// the one behind it is carried by a new task once the app is open again.
  @Test func interruptsOnlyTheRunningOneWhenTheSystemEndsTheTask() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    let first = line.transcribe(try recording(0.1), .atEnd, for: .screen)
    let second = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    await waitUntilHeld(recognizer)
    let expired = scheduler.launch()

    expired.onExpiry?()
    #expect(expired.completions == [false])
    #expect(await first.ending == .failed(.interrupted))
    line.returnedToForeground()
    #expect(scheduler.requests == 2)
    let task = scheduler.launch()
    recognizer.letFirstBlockThrough()

    #expect(await second.ending == .finished(Transcribed(Transcript(segments: []))))
    #expect(task.completions.count == 1)
  }

  /// Guard a shortcut's Transcription against the end of a task it never needed.
  @Test func leavesAShortcutAloneWhenTheSystemEndsTheTask() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = makeLine(hearing: recognizer)
    let shortcut = line.transcribe(try recording(0.1), .next, for: .shortcut)
    let waiting = line.transcribe(try recording(0.2), .atEnd, for: .screen)
    await waitUntilHeld(recognizer)

    scheduler.launch().onExpiry?()
    recognizer.letFirstBlockThrough()

    #expect(await shortcut.ending == .finished(Transcribed(Transcript(segments: []))))
    #expect(await waiting.ending == .finished(Transcribed(Transcript(segments: []))))
  }

  // MARK: The model of a Summary

  /// Guard the memory a language model takes: it is let go when nothing is left to write with
  /// it, and stays loaded between two Summaries that follow each other.
  @Test func releasesTheModelOnceNoSummaryFollows() async throws {
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let line = makeLine(hearing: FakeRecognizer())

    let first = line.summarize(request, with: writer, .atEnd, for: .screen)
    let second = line.summarize(request, with: writer, .atEnd, for: .screen)
    #expect(line.isWriting(with: writer.model))
    for await _ in writer.held { break }
    writer.letThrough()
    _ = await first.ending
    for await _ in writer.held { break }
    #expect(writer.releases == 0)
    writer.letThrough()
    _ = await second.ending

    try await waitUntilReleased(writer)
    #expect(!line.isWriting(with: writer.model))
  }

  /// Guard one model at a time: it is let go before another is loaded, or a Recording is
  /// transcribed.
  @Test(arguments: [true, false])
  func releasesTheModelBeforeOtherWork(_ isSummary: Bool) async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let line = makeLine(hearing: FakeRecognizer(hearing: segments))
    _ = line.summarize(request, with: writer, .atEnd, for: .screen)
    for await _ in writer.held { break }

    let releases = OSAllocatedUnfairLock<Int?>(initialState: nil)
    let note: @MainActor () -> Void = { releases.withLock { $0 = writer.releases } }
    if isSummary {
      let other = FakeWriter(writing: "אחר", model: "2")
      line.summarize(request, with: other, .atEnd, for: .screen).onStart = note
    } else {
      line.transcribe(try recording(0.1), .atEnd, for: .screen).onStart = note
    }
    writer.letThrough()

    for _ in 0..<400 where releases.withLock({ $0 }) == nil {
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(releases.withLock { $0 } == 1)
  }

  /// Guard a Summary that is cancelled: its model counts as at work until it has stopped, and
  /// is then let go. One that is cancelled while it waits needs none.
  @Test func releasesTheModelOfACancelledSummary() async throws {
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let other = FakeWriter(writing: "אחר", model: "2")
    let line = makeLine(hearing: FakeRecognizer())
    let running = line.summarize(request, with: writer, .atEnd, for: .screen)
    let waiting = line.summarize(request, with: other, .atEnd, for: .screen)
    for await _ in writer.held { break }
    #expect(line.isWriting(with: other.model))

    waiting.cancel()
    #expect(!line.isWriting(with: other.model))
    running.cancel()
    #expect(line.isWriting(with: writer.model))

    try await waitUntilReleased(writer)
    #expect(!line.isWriting(with: writer.model))
    #expect(other.requests.isEmpty)
  }

  // MARK: Spellings

  /// Guard who goes first: a Transcription or a Summary that is asked for while a word is being
  /// spelled stops that at once, whatever else waits, and it is begun again after them.
  @Test func stopsASpellingForOtherWork() async throws {
    defer { removeRoot() }
    let speller = FakeWriter(writing: "איות", holding: true)
    let writer = FakeWriter(writing: "סיכום", model: "2")
    let line = makeLine(hearing: FakeRecognizer(hearing: segments))
    var order: [String] = []
    for name in ["one", "two"] {
      line.spell(request, with: speller) { result in
        order.append("\(name) \((try? result.get()) ?? "failed")")
      }
    }
    for await _ in speller.held { break }
    #expect(line.underwayCount == 0)
    #expect(line.isWriting(with: speller.model))

    let transcription = line.transcribe(try recording(0.1), .atEnd, for: .screen)
    transcription.onStart = {
      // Both models would be in memory otherwise.
      order.append("transcription \(speller.cancellations) \(speller.releases)")
    }
    #expect(line.aheadCount(of: transcription) == 0)
    let summary = line.summarize(request, with: writer, .atEnd, for: .screen)
    summary.onStart = { order.append("summary") }
    _ = await summary.ending
    for _ in 0..<2 {
      for await _ in speller.held { break }
      speller.letThrough()
    }
    for _ in 0..<400 where speller.releases < 2 { try await Task.sleep(for: .milliseconds(5)) }

    #expect(order == ["transcription 1 1", "summary", "one איות", "two איות"])
    #expect(speller.requests.count == 3)
    #expect(!line.isWriting(with: speller.model))
  }

  private let request = SummaryRequest(text: "שלום", template: .current)

  private func waitUntilReleased(_ writer: FakeWriter) async throws {
    for _ in 0..<400 where writer.releases == 0 {
      try await Task.sleep(for: .milliseconds(5))
    }
    // The Line goes on right after.
    try await Task.sleep(for: .milliseconds(20))
    #expect(writer.releases == 1)
  }
}
