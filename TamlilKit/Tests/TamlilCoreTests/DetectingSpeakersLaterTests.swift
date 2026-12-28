import Foundation
import TamlilCore
import Testing

/// Specify Speaker Detection on an Entry that has its Transcript already.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  /// What is heard in a Recording, with the times of its words.
  private var timed: [Segment] {
    [
      Segment(
        start: 0.1, end: 0.2, text: "בוקר טוב",
        words: [Word(start: 0.1, text: "בוקר"), Word(start: 0.2, text: " טוב")]),
      Segment(
        start: 0.3, end: 0.4, text: "מה שלומך?",
        words: [Word(start: 0.3, text: "מה"), Word(start: 0.4, text: " שלומך?")]),
    ]
  }

  /// One voice in each of them.
  private var turns: [SpeakerTurn] {
    [SpeakerTurn(start: 0, end: 0.25, voice: 1), SpeakerTurn(start: 0.25, end: 0.5, voice: 0)]
  }

  private var labelled: String { "דובר 1: בוקר טוב\nדובר 2: מה שלומך?" }

  /// The Transcript of an Entry from before the times of words were kept.
  private var untimed: Transcript { Transcript(segments: segments) }

  /// What is shown of the Entry `id`, with its Speakers.
  private func text(of id: Entry.ID, in library: Library<FakeRecognizer>) -> String? {
    library.transcript(of: id)?.lines(labelledBy: library.labelling(of: id))
      .text(includingTimestamps: false)
  }

  private func entry(_ id: Entry.ID, of library: Library<FakeRecognizer>) throws -> Entry {
    try #require(library.entries.first { $0.id == id })
  }

  /// Leave finished Entries on disk in which `heard` was recognized, one for each of `levels`,
  /// and return their ids in that order.
  private func keepFinished(
    hearing heard: [Segment], at levels: [Float] = [0.1]
  ) async throws -> [Entry.ID] {
    let library = openLibrary(hearing: FakeRecognizer(hearing: heard))
    var ids: [Entry.ID] = []
    for level in levels {
      ids.append(try await add(recording("memo \(level)", level: level), to: library).id)
    }
    try await wait { !library.isUnderway }
    return ids
  }

  // MARK: - Asking for it

  /// Guard the point of it: whoever forgot the toggle gets the labels, and the text is not
  /// recognized again for them.
  @Test func labelsAFinishedEntryFromItsSavedText() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: timed)
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    let id = try await add(recording("meeting"), to: library).id
    try await wait { !library.isUnderway }
    #expect(library.entries[0].canDetectSpeakers)
    #expect(library.entries[0].speakers?.standing == nil)

    library.detectSpeakers(of: id)
    #expect(library.entries[0].speakers == .waiting)
    #expect(!library.entries[0].canDetectSpeakers)
    // The models are let go of just after the Entry has its labels.
    try await wait { !library.isUnderway && speakers.requests.last == .release }

    #expect(startCount(of: recognizer) == 1)
    #expect(speakers.requests == [.search(0.5), .release])
    for library in [library, openLibrary(speakers: speakers), openLibrary()] {
      #expect(library.entries[0].speakers == .done)
      #expect(!library.entries[0].canDetectSpeakers)
      #expect(library.transcript(of: id) == Transcript(segments: timed))
      #expect(text(of: id, in: library) == labelled)
    }
    // There is nothing to find out any more.
    library.detectSpeakers(of: id)
    #expect(!library.isUnderway)
  }

  /// Guard a Recording in which nobody speaks, and one that has no Transcript.
  @Test func offersNothingWithoutText() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer, speakers: FakeSpeakers(hearing: turns))
    let id = try await add(recording("silence"), to: library).id
    for await _ in recognizer.firstBlockHeld { break }
    #expect(!library.entries[0].canDetectSpeakers)
    library.detectSpeakers(of: id)
    #expect(library.entries[0].speakers == nil)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(!library.entries[0].canDetectSpeakers)
    library.detectSpeakers(of: id)
    #expect(library.entries[0].speakers == nil)
    #expect(!library.isUnderway)
  }

  /// Guard the way back from every ending without labels, also after a restart.
  @Test(arguments: [SpeakerState.failed, .cancelled, .interrupted], [true, false])
  func offersItAgainWhenItDidNotFinish(_ state: SpeakerState, restarted isRestarted: Bool)
    async throws
  {
    defer { removeRoot() }
    let held = FakeSpeakers(hearing: turns, failing: state == .failed, holding: true)
    let recognizer = FakeRecognizer(hearing: timed)
    let first = openLibrary(hearing: recognizer, speakers: held)
    let added = await first.add(
      try recording("meeting"), options: TranscriptionOptions(detectsSpeakers: true))
    guard case .added(let new) = added else {
      Issue.record("Expected a new Entry, got \(added)")
      return
    }
    try await wait { held.searches.count == 1 }
    switch state {
    case .cancelled: first.cancel(new.id)
    case .interrupted: scheduler.launch().onExpiry?()
    default: held.letThrough()
    }
    try await wait { first.entries[0].speakers == state }
    #expect(first.entries[0].canDetectSpeakers)
    // The engine is still busy with the first one, which nobody wants any more.
    if state != .failed { held.letThrough() }

    // With the same engine it fails once more.
    let library =
      isRestarted ? openLibrary(speakers: FakeSpeakers(hearing: turns)) : first
    #expect(library.entries[0].speakers == state)
    #expect(library.entries[0].canDetectSpeakers)
    library.detectSpeakers(of: new.id)
    #expect(library.entries[0].speakers == .waiting)
    held.letThrough()
    try await wait { !library.isUnderway }

    let isLabelled = isRestarted || state != .failed
    #expect(library.entries[0].speakers == (isLabelled ? .done : .failed))
    #expect((library.labelling(of: new.id) != nil) == isLabelled)
    #expect(library.transcript(of: new.id) == Transcript(segments: timed))
    #expect(startCount(of: recognizer) == 1)
  }

  // MARK: - In the Line

  /// Guard the wait: it goes behind what was there before, is counted wherever that is, and
  /// leaves the text to be read.
  @Test func waitsAtTheEndOfTheLine() async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: timed)[0]
    let recognizer = FakeRecognizer(hearing: timed, holdingFirstBlock: true)
    let speakers = FakeSpeakers(hearing: turns, reporting: [0.5], holding: true)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    let folder = try library.makeFolder(named: "Work", in: nil)
    try library.move(entries: [id], folders: [], to: folder)
    _ = try await add(recording("running", level: 0.2), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await add(recording("next", level: 0.3), to: library)
    library.detectSpeakers(of: id)

    var waiting = try entry(id, of: library)
    #expect(waiting.state == .finished)
    #expect(waiting.isUnderway)
    #expect(!waiting.isRunning)
    #expect(waiting.stateText == "Waiting")
    #expect(waiting.standing == nil)
    #expect(waiting.speakers?.standing == .waitingForSpeakers)
    #expect(waiting.canBeSummarized)
    #expect(library.folder(folder)?.waitingCount == 1)
    #expect(library.folder(folder)?.runningCount == 0)
    #expect(library.aheadCount == 3)
    #expect(library.transcript(of: id) == Transcript(segments: timed))
    #expect(library.rename(id, to: "Renamed"))
    try library.move(entries: [id], folders: [], to: nil)
    waiting = try entry(id, of: library)
    #expect(waiting.speakers == .waiting)

    recognizer.letFirstBlockThrough()
    try await wait { library.entries.contains { $0.progress > 0 && $0.speakers == .detecting } }
    // Nothing of the bar was for the text, which was there.
    let running = try entry(id, of: library)
    #expect(running.progress == 0.5)
    #expect(running.stateText == "Detecting speakers 50%")
    #expect(running.name == "Renamed")
    #expect(recordingsHeard(by: recognizer) == [0.2, 0.3])
    #expect(library.aheadCount == 1)
    let task = scheduler.launch()
    #expect(task.completions.isEmpty)
    speakers.letThrough()
    try await wait { !library.isUnderway }

    #expect(task.completions == [true])
    #expect(text(of: id, in: library) == labelled)
  }

  /// Guard the order after a restart: a waiting request is still there, in its place between an
  /// Entry and a shared Recording that wait for their text, and the choice is not made anew.
  @Test func keepsItsTurnAfterARestart() async throws {
    defer { removeRoot() }
    let ids = try await keepFinished(hearing: timed, at: [0.1, 0.2])
    let held = FakeRecognizer(hearing: timed, holdingFirstBlock: true)
    let closed = openLibrary(hearing: held, speakers: FakeSpeakers(hearing: turns))
    let shared = openUnsaved(beside: closed)
    _ = try await add(recording("running", level: 0.3), to: closed)
    for await _ in held.firstBlockHeld { break }
    closed.detectSpeakers(of: ids[1])
    let options = TranscriptionOptions(detectsSpeakers: true)
    _ = try await share(recording("shared", level: 0.4), to: shared, options: options)
    closed.detectSpeakers(of: ids[0])

    let speakers = FakeSpeakers(hearing: turns)
    let recognizer = FakeRecognizer(hearing: timed)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    for id in ids { #expect(try entry(id, of: library).speakers == .waiting) }
    #expect(library.aheadCount == 2)
    let unsaved = openUnsaved(beside: library)
    try await wait { isIdle(library, unsaved) }

    #expect(speakers.searches == [0.2, 0.4, 0.1])
    #expect(recordingsHeard(by: recognizer) == [0.4])
    for id in ids { #expect(text(of: id, in: library) == labelled) }
    // Only now, so that what was closed does not touch the files meanwhile.
    held.letFirstBlockThrough()
    try await wait { isIdle(closed, shared) }
  }

  /// Guard an Entry whose detection crashes the app: it is not taken up again at every launch.
  @Test func isLeftAloneAfterTheAppWasClosedInTheMiddleOfIt() async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: timed)[0]
    let held = FakeSpeakers(hearing: turns, holding: true)
    let closed = openLibrary(speakers: held)
    closed.detectSpeakers(of: id)
    try await wait { held.searches.count == 1 }

    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(speakers: speakers)
    _ = openUnsaved(beside: library)
    #expect(!library.isUnderway)
    #expect(library.entries[0].speakers == .interrupted)
    #expect(library.entries[0].speakers?.standing == .speakersNotDetected)
    #expect(library.entries[0].canDetectSpeakers)
    #expect(speakers.searches.isEmpty)
    held.letThrough()
    try await wait { !closed.isUnderway }
  }

  /// Guard skipping its turn, which leaves the rest of the Line as it is, and asking again.
  @Test func cancelsOneThatIsWaiting() async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: timed)[0]
    let recognizer = FakeRecognizer(hearing: timed, holdingFirstBlock: true)
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    _ = try await add(recording("running", level: 0.2), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    library.detectSpeakers(of: id)
    library.cancel(id)

    for library in [library, openLibrary()] {
      let entry = try entry(id, of: library)
      #expect(entry.state == .finished)
      #expect(entry.speakers == .cancelled)
      #expect(!entry.isUnderway)
      #expect(entry.canDetectSpeakers)
      #expect(library.transcript(of: id) == Transcript(segments: timed))
    }
    #expect(library.aheadCount == 1)
    library.detectSpeakers(of: id)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(speakers.searches == [0.1])
    #expect(text(of: id, in: library) == labelled)
  }

  /// Guard deleting it at either point.
  @Test(arguments: [true, false])
  func deletesOneWhoseSpeakersWereAskedFor(whileItRuns isRunning: Bool) async throws {
    defer { removeRoot() }
    let ids = try await keepFinished(hearing: timed, at: [0.1, 0.2])
    let speakers = FakeSpeakers(hearing: turns, holding: true)
    let library = openLibrary(speakers: speakers)
    for id in ids { library.detectSpeakers(of: id) }
    try await wait { speakers.searches == [0.1] }
    try library.delete(isRunning ? ids[0] : ids[1])
    speakers.letThrough()
    speakers.letThrough()
    try await wait { !library.isUnderway && speakers.requests.last == .release }

    let left = isRunning ? ids[1] : ids[0]
    #expect(library.entries.map(\.id) == [left])
    #expect(text(of: left, in: library) == labelled)
    #expect(speakers.searches == (isRunning ? [0.1, 0.2] : [0.1]))
    let gone = isRunning ? ids[0] : ids[1]
    #expect(try !filesKept().contains { $0.contains(gone.uuidString) })
  }

  /// Guard a phone without a speech model, which has nothing to recognize here.
  @Test func needsNoSpeechModelForASavedText() async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: timed)[0]
    let speakers = FakeSpeakers(hearing: turns)
    let library = Library<FakeRecognizer>(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line(speakers: speakers) { throw TranscriptionFailure.modelUnavailable })
    let waiting = try await add(recording("new", level: 0.2), to: library)
    library.detectSpeakers(of: id)
    try await wait { !(library.entries.first { $0.id == id }?.isUnderway ?? true) }

    #expect(text(of: id, in: library) == labelled)
    #expect(state(of: waiting, in: library) == .waiting)
  }

  /// Guard labels against the app being updated with a newer speech model: they belong to the
  /// Transcript that is shown, whichever model made it.
  @Test func labelsTheTranscriptOfAnEarlierModel() async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: timed)[0]
    let recognizer = FakeRecognizer(hearing: timed)
    let library = openLibrary(
      hearing: recognizer, model: "2", speakers: FakeSpeakers(hearing: turns))
    library.detectSpeakers(of: id)
    try await wait { !library.isUnderway }

    #expect(startCount(of: recognizer) == 0)
    for commit in ["1", "2"] {
      #expect(text(of: id, in: openLibrary(model: commit)) == labelled)
    }
  }

  // MARK: - Without the times of words

  /// Guard an Entry of an earlier version: its text is there to read until the new one is, which
  /// is found by a search from then on.
  @Test(arguments: ["1", "2"])
  func transcribesAnEntryWithoutWordTimesAgainFirst(byModel commit: String) async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: segments)[0]
    let again =
      timed + [
        Segment(
          start: 0.45, end: 0.5, text: "להתראות", words: [Word(start: 0.45, text: "להתראות")])
      ]
    let recognizer = FakeRecognizer(
      hearing: again, reporting: [LiveText(segments: again)], holdingSecondBlock: true)
    let speakers = FakeSpeakers(hearing: turns, holding: true)
    let library = openLibrary(hearing: recognizer, model: commit, speakers: speakers)
    library.search(for: "להתראות")
    try await wait { library.searchResults != nil }
    #expect(library.searchResults?.entries.isEmpty == true)
    library.detectSpeakers(of: id)
    try await wait { library.entries[0].progress > 0 }

    #expect(library.entries[0].state == .finished)
    #expect(library.entries[0].speakers == .detecting)
    #expect(library.entries[0].liveText == LiveText())
    #expect(library.entries[0].standing == nil)
    #expect(library.transcript(of: id) == untimed)
    recognizer.letSecondBlockThrough()
    try await wait { speakers.searches.count == 1 }
    try await wait { library.transcript(of: id) == Transcript(segments: again) }
    #expect(library.entries[0].speakers == .detecting)
    #expect(library.entries[0].openingLine == "בוקר טוב מה שלומך? להתראות")
    try await wait { library.searchResults?.entries.map(\.id) == [id] }

    speakers.letThrough()
    try await wait { !library.isUnderway }
    #expect(startCount(of: recognizer) == 1)
    for library in [library, openLibrary(model: commit)] {
      #expect(library.entries[0].speakers == .done)
      #expect(text(of: id, in: library) == labelled + "\nדובר 2: להתראות")
    }
  }

  /// How a second Transcription can come to nothing.
  enum Mishap: CaseIterable {
    case cancelledInLine, cancelled, interrupted, closed, failed, nothingHeard, notSaved
  }

  /// Guard the text that is there against all of them.
  @Test(arguments: Mishap.allCases)
  func keepsTheOldTextUntilThereIsANewOne(_ mishap: Mishap) async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: segments)[0]
    let recognizer = FakeRecognizer(
      hearing: mishap == .nothingHeard ? [] : timed, holdingFirstBlock: mishap != .failed,
      failingFirstStream: mishap == .failed)
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    let transcripts = root.appending(path: "Library/Entries/\(id.uuidString)/Transcripts")
    let aside = root.appending(path: "Aside")
    library.detectSpeakers(of: id)
    if mishap == .cancelledInLine { library.cancel(id) }
    if mishap != .failed, mishap != .cancelledInLine {
      for await _ in recognizer.firstBlockHeld { break }
    }
    switch mishap {
    case .cancelled: library.cancel(id)
    case .interrupted: scheduler.launch().onExpiry?()
    case .notSaved:
      // A file where the folder has to be, so that nothing can be written there.
      try FileManager.default.moveItem(at: transcripts, to: aside)
      try Data().write(to: transcripts)
    case .cancelledInLine, .closed, .failed, .nothingHeard: break
    }
    if mishap != .closed {
      recognizer.letFirstBlockThrough()
      try await wait { library.aheadCount == 0 && !library.isUnderway }
    }
    if mishap == .notSaved {
      try FileManager.default.removeItem(at: transcripts)
      try FileManager.default.moveItem(at: aside, to: transcripts)
    }

    let expected: SpeakerState =
      switch mishap {
      case .cancelledInLine, .cancelled: .cancelled
      case .interrupted, .closed: .interrupted
      case .failed, .nothingHeard, .notSaved: .failed
      }
    let working = FakeSpeakers(hearing: turns)
    let restarted = openLibrary(hearing: FakeRecognizer(hearing: timed), speakers: working)
    for library in mishap == .closed ? [restarted] : [library, restarted] {
      #expect(library.entries[0].state == .finished)
      #expect(library.entries[0].speakers == expected)
      #expect(library.entries[0].openingLine == "בוקר טוב מה שלומך?")
      #expect(library.entries[0].canDetectSpeakers)
      #expect(library.transcript(of: id) == untimed)
      #expect(library.labelling(of: id) == nil)
    }
    #expect(speakers.searches.isEmpty)

    restarted.detectSpeakers(of: id)
    try await wait { !restarted.isUnderway }
    #expect(text(of: id, in: restarted) == labelled)
    if mishap == .closed {
      recognizer.letFirstBlockThrough()
      try await wait { !library.isUnderway }
    }
  }

  /// Guard what was gained by then: once the new text is saved, the next try goes on from it.
  @Test func recognizesTheTextOnlyOnceMore() async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: segments)[0]
    let recognizer = FakeRecognizer(hearing: timed)
    let speakers = FakeSpeakers(hearing: turns, holding: true)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    library.detectSpeakers(of: id)
    try await wait { speakers.searches.count == 1 }
    library.cancel(id)
    #expect(library.transcript(of: id) == Transcript(segments: timed))
    library.detectSpeakers(of: id)
    speakers.letThrough()
    speakers.letThrough()
    try await wait { !library.isUnderway }

    #expect(startCount(of: recognizer) == 1)
    #expect(text(of: id, in: library) == labelled)
  }

  /// Guard one that no speech model could be loaded for, which the text cannot do without: it
  /// keeps waiting, and can be cancelled there.
  @Test(arguments: [true, false])
  func waitsForASpeechModel(untilCancelled isCancelled: Bool) async throws {
    defer { removeRoot() }
    let id = try await keepFinished(hearing: segments)[0]
    let closed = openLibraryWithoutAModel()
    closed.detectSpeakers(of: id)
    // Long enough for the Line to have given it up.
    try await Task.sleep(for: .milliseconds(50))
    #expect(closed.entries[0].speakers == .waiting)
    #expect(closed.aheadCount == 1)
    #expect(closed.transcript(of: id) == untimed)
    if isCancelled { closed.cancel(id) }

    let library = openLibrary(
      hearing: FakeRecognizer(hearing: timed), speakers: FakeSpeakers(hearing: turns))
    _ = openUnsaved(beside: library)
    try await wait { !library.isUnderway }
    #expect(library.entries[0].speakers == (isCancelled ? .cancelled : .done))
    #expect(library.transcript(of: id) == (isCancelled ? untimed : Transcript(segments: timed)))
  }

  // MARK: - Recordings that were shared

  /// Guard a shared Recording that is saved without labels: its Entry offers them.
  @Test(arguments: [true, false])
  func offersItInTheEntryOfASharedRecording(savedWhileItRan isRunning: Bool) async throws {
    defer { removeRoot() }
    let held = FakeSpeakers(hearing: turns, failing: true, holding: true)
    let closed = openLibrary(hearing: FakeRecognizer(hearing: timed), speakers: held)
    let unsaved = openUnsaved(beside: closed)
    let options = TranscriptionOptions(detectsSpeakers: true)
    let id = try await share(recording("meeting"), to: unsaved, options: options).id
    try await wait { held.searches.count == 1 }
    if isRunning { #expect(try await !save(id, of: unsaved).canDetectSpeakers) }
    held.letThrough()
    try await wait { isIdle(closed, unsaved) }
    if !isRunning { #expect(try await save(id, of: unsaved).canDetectSpeakers) }
    #expect(closed.entries[0].speakers == .failed)
    #expect(closed.entries[0].canDetectSpeakers)

    let library = openLibrary(speakers: FakeSpeakers(hearing: turns))
    library.detectSpeakers(of: id)
    try await wait { !library.isUnderway }
    #expect(text(of: id, in: library) == labelled)
  }
}
