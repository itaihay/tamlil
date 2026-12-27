import Foundation
import TamlilCore
import Testing

/// Specify saving an Unsaved Recording that has no Transcript yet: it is an Entry at once, and
/// whatever is being done about it goes on there.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var transcript: Transcript { Transcript(segments: segments) }

  /// How many Transcriptions `recognizer` has begun.
  private func startCount(of recognizer: FakeRecognizer) -> Int {
    recognizer.requests.count { $0 == .start }
  }

  // MARK: While it waits

  /// Guard its place in the Line, among both kinds, and also when the app is closed before its
  /// turn.
  @Test(arguments: [false, true])
  func keepsThePlaceOfOneSavedWhileItWaits(afterARestart isRestarted: Bool) async throws {
    defer { removeRoot() }
    let held = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    var library = openLibrary(hearing: held)
    var unsaved = openUnsaved(beside: library)
    _ = try await add(recording("running", level: 0.1), to: library)
    for await _ in held.firstBlockHeld { break }
    _ = try await share(recording("before", level: 0.2), to: unsaved)
    let shared = try await share(recording("saved", level: 0.3), to: unsaved)
    _ = try await share(recording("after", level: 0.4), to: unsaved)
    _ = try await add(recording("last", level: 0.5), to: library)
    #expect(shared.canBeSaved)

    let saved = try await save(shared.id, of: unsaved)
    #expect(saved.id == shared.id)
    #expect(saved.stateText == "Waiting")
    #expect(unsaved.recordings.map(\.name) == ["after", "before"])

    let closed = library
    var recognizer = held
    if isRestarted {
      recognizer = FakeRecognizer(hearing: segments)
      library = openLibrary(hearing: recognizer)
      unsaved = openUnsaved(beside: library)
      #expect(unsaved.recordings.map(\.name) == ["after", "before"])
    } else {
      held.letFirstBlockThrough()
    }
    try await wait { isIdle(library, unsaved) }

    // The one that was running is interrupted by the restart.
    #expect(
      recordingsHeard(by: recognizer) == (isRestarted ? [] : [0.1]) + [0.2, 0.3, 0.4, 0.5])
    #expect(library.transcript(of: shared.id) == transcript)
    for recording in unsaved.recordings { try unsaved.dismiss(recording.id) }
    #expect(try unsavedFiles().isEmpty)
    if isRestarted {
      // Only now, so that what was closed does not touch the files meanwhile.
      held.letFirstBlockThrough()
      try await wait { !closed.isUnderway }
    }
  }

  /// Guard an app that is closed in the middle of such a save: it is held once, and transcribed
  /// once.
  @Test func transcribesOnceWhenTheAppWasClosedInTheMiddleOfTheSave() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibraryWithoutAModel())
    let id = try await share(recording("memo"), to: unsaved).id
    let directory = root.appending(path: "Unsaved")
    let aside = root.appending(path: "Aside")
    try FileManager.default.copyItem(at: directory, to: aside)
    _ = try await save(id, of: unsaved)
    try? FileManager.default.removeItem(at: directory)
    try FileManager.default.moveItem(at: aside, to: directory)

    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let reopened = openUnsaved(beside: library)
    #expect(reopened.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
    try await wait { isIdle(library, reopened) }

    #expect(startCount(of: recognizer) == 1)
    #expect(library.transcript(of: id) == transcript)
  }

  /// Guard one left waiting because the speech model could not be loaded: it goes on once
  /// something else is added, before that.
  @Test func goesOnWithOneSavedForWantOfASpeechModel() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    var isThere = false
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line(scheduler: scheduler) {
        guard isThere else { throw TranscriptionFailure.modelUnavailable }
        return Transcriber(recognizer: recognizer)
      })
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("saved", level: 0.1), to: unsaved).id
    // Until the Line has given up on it.
    try await wait { scheduler.withdrawals == 1 }
    #expect(try await save(id, of: unsaved).state == .waiting)
    #expect(library.aheadCount == 1)

    isThere = true
    _ = try await add(recording("last", level: 0.2), to: library)
    try await wait { !library.isUnderway }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.2])
    #expect(library.transcript(of: id) == transcript)
  }

  // MARK: While it runs

  /// Guard the work already done: the Entry shows how far it is and the text so far
  /// from the start, and gets its Transcript without the engine starting again.
  @Test func goesOnInTheEntryWithOneSavedWhileItRuns() async throws {
    defer { removeRoot() }
    let text = LiveText(segments: [segments[0]])
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [text], holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("memo", seconds: 45), to: unsaved).id
    try await wait { unsaved.recordings[0].progress > 0 }
    let running = try recording(id, in: unsaved)
    #expect(running.canBeSaved)

    let saved = try await save(id, of: unsaved)
    #expect(unsaved.recordings.isEmpty)
    #expect(saved.state == .transcribing)
    #expect(saved.progress == running.progress)
    #expect(saved.liveText == text)

    recognizer.letSecondBlockThrough()
    try await wait { library.entries[0].state == .finished }

    #expect(startCount(of: recognizer) == 1)
    #expect(library.entries[0].openingLine == "בוקר טוב מה שלומך?")
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.entries.map(\.state) == [.finished])
      #expect(library.transcript(of: id) == transcript)
    }
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard what is seen of it after the save, while it gets further.
  @Test func showsTheEntryGettingFurther() async throws {
    defer { removeRoot() }
    let text = LiveText(segments: [segments[0]])
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [text], holdingFirstBlock: true, holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("memo", seconds: 45), to: unsaved).id
    for await _ in recognizer.firstBlockHeld { break }
    #expect(try await save(id, of: unsaved).progress == 0)

    recognizer.letFirstBlockThrough()
    try await wait { library.entries[0].progress > 0 }

    #expect(library.entries[0].state == .transcribing)
    #expect(library.entries[0].liveText == text)
    recognizer.letSecondBlockThrough()
    try await wait { library.entries[0].state == .finished }
  }

  /// Guard a Transcription that ends at any moment of the save, which here waits for another
  /// addition: wherever it ended, the Entry has the Transcript.
  @Test func losesNoTranscriptThatIsFinishedDuringTheSave() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("memo", level: 0.1), to: unsaved).id
    for await _ in recognizer.firstBlockHeld { break }
    let long = try recording("long", level: 0.2, seconds: 600)

    async let adding = library.add(long)
    async let saving = unsaved.save(id)
    recognizer.letFirstBlockThrough()
    let (_, addition) = await (adding, saving)
    guard case .added(let saved) = addition else {
      Issue.record("Expected a new Entry, got \(String(describing: addition))")
      return
    }
    #expect(saved.id == id)
    try await wait { isIdle(library, unsaved) }

    #expect(library.entries.map(\.state) == [.finished, .finished])
    #expect(library.transcript(of: id) == transcript)
    #expect(startCount(of: recognizer) == 2)
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard a file that crashes the app, which is left alone at the next launch as an Entry too.
  @Test func marksASavedOneThatWasRunningAsInterrupted() async throws {
    defer { removeRoot() }
    let held = FakeRecognizer(holdingFirstBlock: true)
    let closed = openLibrary(hearing: held)
    let closedUnsaved = openUnsaved(beside: closed)
    let id = try await share(recording("memo"), to: closedUnsaved).id
    for await _ in held.firstBlockHeld { break }
    _ = try await save(id, of: closedUnsaved)

    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    #expect(library.entries.map(\.state) == [.interrupted])
    #expect(unsaved.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
    try await Task.sleep(for: .milliseconds(50))
    #expect(recognizer.requests.isEmpty)

    library.tryAgain(id)
    try await wait { library.entries[0].state == .finished }
    #expect(library.transcript(of: id) == transcript)
    // Only now, so that what was closed does not touch the files meanwhile.
    held.letFirstBlockThrough()
    try await wait { !closed.isUnderway }
  }

  // MARK: What the Entry can do with it

  /// Guard cancelling in the Entry, whether it waits or runs, and trying it again there, from
  /// the audio that the Entry has.
  @Test(arguments: [false, true])
  func cancelsAndTriesAgainInTheEntry(whileItRuns isRunning: Bool) async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    if !isRunning { _ = try await add(recording("running", level: 0.1), to: library) }
    let id = try await share(recording("saved", level: 0.2), to: unsaved).id
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await save(id, of: unsaved)

    library.cancel(id)
    #expect(try entry(id, in: library).state == .cancelled)
    #expect(try unsavedFiles().isEmpty)
    library.tryAgain(id)
    #expect(try entry(id, in: library).state == .waiting)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(levelsHeard(by: recognizer) == [isRunning ? 0.2 : 0.1, 0.2])
    #expect(library.transcript(of: id) == transcript)
  }

  /// Guard deleting the new Entry before it has its Transcript: nothing of it is left or comes
  /// back as unsaved, and the next in the Line starts.
  @Test(arguments: [false, true])
  func deletesTheEntryForGood(whileItRuns isRunning: Bool) async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    if !isRunning { _ = try await add(recording("running", level: 0.1), to: library) }
    let id = try await share(recording("saved", level: 0.2), to: unsaved).id
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await add(recording("next", level: 0.3), to: library)
    _ = try await save(id, of: unsaved)

    try library.delete(id)

    #expect(try unsavedFiles().isEmpty)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(recordingsHeard(by: recognizer) == [isRunning ? 0.2 : 0.1, 0.3])
    #expect(try !filesKept().contains { $0.contains(id.uuidString) })
    let reopened = openLibraryWithoutAModel()
    #expect(openUnsaved(beside: reopened).recordings.isEmpty)
    #expect(!reopened.entries.contains { $0.id == id })
  }

  // MARK: After it ended without a Transcript

  /// Guard one to try again later from the Library: it is an Entry in the state it was in, and
  /// nothing starts by itself.
  @Test(arguments: [Entry.State.failed, .cancelled, .interrupted])
  func savesOneThatEndedWithoutATranscript(as state: Entry.State) async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(
      hearing: segments, holdingFirstBlock: state != .failed,
      failingFirstStream: state == .failed)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("memo"), to: unsaved).id
    if state != .failed {
      for await _ in recognizer.firstBlockHeld { break }
      if state == .cancelled {
        unsaved.cancel(id)
      } else {
        // The system ends the background task.
        scheduler.launch().onExpiry?()
      }
      recognizer.letFirstBlockThrough()
    }
    try await wait { unsaved.recordings[0].state == state && library.aheadCount == 0 }
    #expect(unsaved.recordings[0].canBeSaved)

    let saved = try await save(id, of: unsaved)

    #expect(saved.state == state)
    #expect(saved.canBeTriedAgain)
    #expect(saved.standing == state.standing)
    #expect(openLibraryWithoutAModel().entries == [saved])
    #expect(try unsavedFiles().isEmpty)
    #expect(startCount(of: recognizer) == 1)
    library.tryAgain(id)
    try await wait { library.entries[0].state == .finished }
    #expect(library.transcript(of: id) == transcript)
  }

  // MARK: When saving fails

  /// Guard a full phone: it stays unsaved, and its Transcription goes on there.
  @Test func goesOnUnsavedWhenSavingFails() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let unsaved = openUnsaved(beside: openLibrary(hearing: recognizer))
    let id = try await share(recording("memo"), to: unsaved).id
    for await _ in recognizer.firstBlockHeld { break }
    try Data().write(to: root.appending(path: "Library"))

    #expect(await unsaved.save(id) == .failed(.notSaved))
    #expect(unsaved.recordings.map(\.state) == [.transcribing])
    recognizer.letFirstBlockThrough()
    try await wait { unsaved.recordings[0].state == .finished }

    #expect(unsaved.transcript(of: id) == transcript)
  }
}
