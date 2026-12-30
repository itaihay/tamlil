import Foundation
import TamlilCore
import Testing

/// Specify the turns that Unsaved Recordings take in the Line, among each other and among the
/// Entries, before and after the app is closed.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  /// Return the levels of the Recordings `recognizer` heard, in order, each once however long
  /// it is.
  func recordingsHeard(by recognizer: FakeRecognizer) -> [Float] {
    levelsHeard(by: recognizer).reduce(into: []) { heard, level in
      if heard.last != level { heard.append(level) }
    }
  }

  /// Whether nothing is waiting or being transcribed in either of the two.
  func isIdle(
    _ library: Library<FakeRecognizer>, _ unsaved: UnsavedRecordings<FakeRecognizer>
  ) -> Bool {
    !library.isUnderway && !unsaved.recordings.contains(where: \.isUnderway)
  }

  // MARK: Sharing while Tamlil is busy

  /// Guard handing over several and walking away: each is listed, in the order they were
  /// shared although the first takes longest to look at. They are transcribed in the order they
  /// were started, behind what was there, and every Transcript can be read.
  @Test func transcribesWhatIsSharedMeanwhileInOrder() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    _ = try await add(recording("running", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await add(recording("waiting", level: 0.2), to: library)

    unsaved.receive(try recording("one", level: 0.3, seconds: 10))
    unsaved.receive(try recording("two", level: 0.4))
    unsaved.receive(try recording("three", level: 0.5))
    try await wait { unsaved.arrivals.count == 3 }

    #expect(unsaved.recordings.map(\.name) == ["three", "two", "one"])
    #expect(unsaved.takeArrivals() == unsaved.recordings.reversed().map { .kept($0.id) })
    #expect(unsaved.arrivals.isEmpty)
    for index in [1, 2, 0] {
      unsaved.start(unsaved.recordings[index].id, options: TranscriptionOptions(), tags: [])
    }
    #expect(unsaved.recordings.map(\.stateText) == ["Waiting", "Waiting", "Waiting"])
    #expect(unsaved.recordings.map(\.standing?.title).allSatisfy { $0 == "Waiting its turn" })
    recognizer.letFirstBlockThrough()
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.2, 0.4, 0.3, 0.5])
    for recording in unsaved.recordings {
      #expect(unsaved.transcript(of: recording.id) == Transcript(segments: segments))
    }
  }

  /// Guard the order of a file that is added right behind a shared one, which is still being
  /// looked at: only one that is started has a place in the Line.
  @Test func putsAFileAddedAfterASharedOneBeforeThatIsStarted() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer()
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)

    unsaved.receive(try recording("shared", level: 0.1, seconds: 10))
    _ = try await add(recording("added", level: 0.2), to: library)
    let shared = try #require(unsaved.recordings.first)
    unsaved.start(shared.id, options: TranscriptionOptions(), tags: [])
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.2, 0.1])
  }

  /// Guard a Summary that is being made, behind which an Unsaved Recording waits as well.
  @Test func waitsBehindASummary() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let entry = try await addFinished("memo", level: 0.1, to: library)
    library.summarize(entry.id, description: nil)
    for await _ in writer.held { break }

    let id = try await share(recording("shared", level: 0.2), to: unsaved).id
    #expect(unsaved.recordings.map(\.state) == [.waiting])

    writer.letThrough()
    try await wait { unsaved.recordings[0].state == .finished }
    #expect(unsaved.transcript(of: id) != nil)
    #expect(library.entries[0].hasSummary)
  }

  /// Guard a shortcut, which is stuck until it has its text.
  @Test func letsAShortcutGoFirst() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = Line(scheduler: scheduler) { Transcriber(recognizer: recognizer) }
    let library = Library(
      directory: root.appending(path: "Library"), line: line)
    let unsaved = openUnsaved(beside: library)
    _ = try await share(recording("running", level: 0.1), to: unsaved)
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await share(recording("shared", level: 0.2), to: unsaved)
    _ = try await add(recording("added", level: 0.3), to: library)

    let shortcut = line.transcribe(
      try recording("shortcut", level: 0.4), .next, for: .shortcut)
    recognizer.letFirstBlockThrough()
    _ = await shortcut.ending
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.4, 0.2, 0.3])
  }

  // MARK: One of several

  /// Guard the rest of the Line: cancelling the one that runs starts the next and no more, and
  /// one that waits can be cancelled, or dismissed without a question.
  @Test func leavesTheRestWaitingWhenOneIsCancelledOrDismissed() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    var ids: [UnsavedRecording.ID] = []
    for index in 1...5 {
      ids.append(
        try await share(recording("\(index)", level: Float(index) / 10), to: unsaved).id)
    }
    for await _ in recognizer.firstBlockHeld { break }

    unsaved.cancel(ids[0])
    unsaved.cancel(ids[1])
    #expect(try recording(ids[2], in: unsaved).dismissal == nil)
    try unsaved.dismiss(ids[2])
    #expect(
      unsaved.recordings.map(\.state) == [.waiting, .waiting, .cancelled, .cancelled])
    recognizer.letFirstBlockThrough()
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.4, 0.5])
    #expect(
      unsaved.recordings.map(\.state) == [.finished, .finished, .cancelled, .cancelled])
  }

  /// Guard against one bad file costing the person the rest: neither one whose Transcription
  /// fails nor one that is not audio holds up those behind it.
  @Test func goesOnAfterOneThatFails() async throws {
    defer { removeRoot() }
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: segments, failingFirstStream: true))
    let unsaved = openUnsaved(beside: library)

    unsaved.receive(try recording("one", level: 0.1))
    unsaved.receive(try brokenFile("two"))
    unsaved.receive(try recording("three", level: 0.3))
    try await wait { unsaved.arrivals.count == 3 }
    for recording in unsaved.recordings.reversed() {
      unsaved.start(recording.id, options: TranscriptionOptions(), tags: [])
    }
    try await wait { isIdle(library, unsaved) }

    #expect(unsaved.recordings.map(\.name) == ["three", "two", "one"])
    #expect(unsaved.recordings.map(\.state) == [.finished, .failed, .failed])
  }

  // MARK: Closing the app

  /// Guard the order in which everything was asked for, across Entries and Unsaved Recordings,
  /// when the app is opened again. Nothing starts before both are known.
  @Test func goesOnInOneOrderAfterARestart() async throws {
    defer { removeRoot() }
    let closed = openLibraryWithoutAModel()
    let closedUnsaved = openUnsaved(beside: closed)
    _ = try await share(recording("one", level: 0.1), to: closedUnsaved)
    _ = try await add(recording("two", level: 0.2), to: closed)
    _ = try await share(recording("three", level: 0.3), to: closedUnsaved)
    _ = try await share(recording("four", level: 0.4), to: closedUnsaved)
    _ = try await add(recording("five", level: 0.5), to: closed)

    let recognizer = FakeRecognizer()
    let library = openLibrary(hearing: recognizer)
    try await Task.sleep(for: .milliseconds(50))
    #expect(recognizer.requests.isEmpty)
    let unsaved = openUnsaved(beside: library)
    // What is asked for from now on goes behind them.
    _ = try await add(recording("six", level: 0.6), to: library)
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.2, 0.3, 0.4, 0.5, 0.6])
  }

  /// Guard Try Again: ahead of everything that is waiting, whichever of the two it is and
  /// whichever they are, and still so when the app is closed before its turn.
  @Test(arguments: [false, true])
  func triesAgainAheadOfBothKinds(afterARestart isRestarted: Bool) async throws {
    defer { removeRoot() }
    let held = FakeRecognizer(holdingFirstBlock: true)
    var library = openLibrary(hearing: held)
    var unsaved = openUnsaved(beside: library)
    _ = try await add(recording("running", level: 0.1), to: library)
    for await _ in held.firstBlockHeld { break }
    let entry = try await add(recording("entry", level: 0.2), to: library)
    let shared = try await share(recording("shared", level: 0.3), to: unsaved)
    _ = try await add(recording("waiting entry", level: 0.4), to: library)
    _ = try await share(recording("waiting shared", level: 0.5), to: unsaved)

    library.cancel(entry.id)
    unsaved.cancel(shared.id)
    unsaved.tryAgain(shared.id)
    library.tryAgain(entry.id)

    let closed = library
    var recognizer = held
    if isRestarted {
      recognizer = FakeRecognizer()
      library = openLibrary(hearing: recognizer)
      unsaved = openUnsaved(beside: library)
    } else {
      held.letFirstBlockThrough()
    }
    try await wait { isIdle(library, unsaved) }

    // The one that was running is interrupted by the restart.
    #expect(
      recordingsHeard(by: recognizer) == (isRestarted ? [] : [0.1]) + [0.2, 0.3, 0.4, 0.5])
    if isRestarted {
      // Only now, so that what was closed does not touch the files meanwhile.
      held.letFirstBlockThrough()
      try await wait { !closed.isUnderway }
    }
  }

  /// Guard those left waiting because the speech model could not be loaded: they count as
  /// ahead of a new one, and go on in the order they came, of whichever kind they are.
  @Test func keepsTheOrderOfBothKindsWithoutASpeechModel() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer()
    var isThere = false
    let library = Library(
      directory: root.appending(path: "Library"),
      line: Line(scheduler: scheduler) {
        guard isThere else { throw TranscriptionFailure.modelUnavailable }
        return Transcriber(recognizer: recognizer)
      })
    let unsaved = openUnsaved(beside: library)
    for (index, isShared) in [true, false, true].enumerated() {
      let file = try recording("\(index)", level: Float(index + 1) / 10)
      if isShared {
        _ = try await share(file, to: unsaved)
      } else {
        _ = try await add(file, to: library)
      }
      // Until the Line has given up on it.
      try await wait { scheduler.withdrawals == index + 1 }
    }
    #expect(library.aheadCount == 3)

    isThere = true
    _ = try await add(recording("last", level: 0.4), to: library)
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.2, 0.3, 0.4])
    #expect(library.aheadCount == 0)
  }
}
