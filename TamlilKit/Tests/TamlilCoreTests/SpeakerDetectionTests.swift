import Foundation
import TamlilCore
import Testing
import os

/// Specify Speaker Detection as the last part of a Transcription, for the Library and for what is
/// shared.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var detecting: TranscriptionOptions { TranscriptionOptions(detectsSpeakers: true) }

  /// One voice in each of the `segments`.
  private var turns: [SpeakerTurn] {
    [SpeakerTurn(start: 0, end: 0.25, voice: 1), SpeakerTurn(start: 0.25, end: 0.5, voice: 0)]
  }

  private var transcript: Transcript { Transcript(segments: segments) }

  /// What is shown of the Entry or the Unsaved Recording `id`, with its Speakers.
  private func text(of id: UUID, in keeper: any RecordingKeeper) -> String? {
    keeper.transcript(of: id)?.lines(labelledBy: keeper.labelling(of: id))
      .text(includingTimestamps: false)
  }

  private var labelled: String { "דובר 1: בוקר טוב\nדובר 2: מה שלומך?" }

  /// Add a Recording whose Speakers are to be detected.
  private func addDetecting(
    _ recording: URL, to library: Library<FakeRecognizer>
  ) async throws -> Entry {
    let addition = await library.add(recording, options: detecting)
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    return entry
  }

  /// Open a Library in which the Speakers of a new Entry are being detected.
  private func openDetecting(
    with speakers: FakeSpeakers, player: Player? = nil
  ) async throws -> (library: Library<FakeRecognizer>, id: Entry.ID) {
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: segments), player: player, speakers: speakers)
    let id = try await addDetecting(recording("meeting", level: 0.1), to: library).id
    try await wait { library.entries.first { $0.id == id }?.speakers == .detecting }
    return (library, id)
  }

  // MARK: - The labels

  /// Guard the whole path: the labels are saved beside the Transcript, which stays as it was, and
  /// are there after a restart.
  @Test func labelsTheLinesOfAnEntry() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: speakers)
    let id = try await addDetecting(recording("meeting"), to: library).id
    // The models are let go of just after the Entry has its labels.
    try await wait { !library.isUnderway && speakers.requests.last == .release }

    #expect(library.entries[0].state == .finished)
    #expect(library.entries[0].speakers == .done)
    for library in [library, openLibrary(speakers: speakers), openLibrary()] {
      #expect(library.transcript(of: id) == transcript)
      #expect(text(of: id, in: library) == labelled)
      #expect(library.labelling(of: id)?.models == speakers.models)
      #expect(library.entries[0].speakers == .done)
      #expect(library.entries[0].options == detecting)
    }
    #expect(speakers.requests == [.search(0.5), .release])
  }

  /// Guard everyone who does not turn it on.
  @Test func leavesTheSpeakerModelsAloneWhenItIsOff() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: speakers)
    let id = try await add(recording("memo"), to: library).id
    try await wait { !library.isUnderway }

    #expect(speakers.requests.isEmpty)
    #expect(library.entries[0].speakers == nil)
    #expect(library.labelling(of: id) == nil)
    #expect(text(of: id, in: library) == transcript.text(includingTimestamps: false))
  }

  @Test func looksForNobodyInARecordingWithoutSpeech() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(), speakers: speakers)
    _ = try await addDetecting(recording("silence"), to: library)
    try await wait { !library.isUnderway }

    #expect(speakers.searches.isEmpty)
    #expect(library.entries[0].state == .finished)
    #expect(library.entries[0].speakers == nil)
  }

  /// Guard the saved Transcript against the splitting of its Segments, which only the labels
  /// show, and a search of the Library, which opens the page at words on both sides of a split.
  @Test func splitsASegmentOnlyWhereItsSpeakersAreShown() async throws {
    defer { removeRoot() }
    let segment = Segment(
      start: 0.1, end: 1.6, text: "כמה זמן? שעה.",
      words: [
        Word(start: 0.1, text: "כמה"), Word(start: 0.5, text: " זמן?"),
        Word(start: 1.6, text: " שעה."),
      ])
    let speakers = FakeSpeakers(hearing: [
      SpeakerTurn(start: 0, end: 0.9, voice: 0), SpeakerTurn(start: 1, end: 1.9, voice: 1),
    ])
    let library = openLibrary(hearing: FakeRecognizer(hearing: [segment]), speakers: speakers)
    let id = try await addDetecting(recording("meeting", seconds: 2), to: library).id
    try await wait { !library.isUnderway }

    #expect(text(of: id, in: library) == "דובר 1: כמה זמן?\nדובר 2: שעה.")
    for library in [library, openLibrary()] {
      let transcript = try #require(library.transcript(of: id))
      #expect(transcript == Transcript(segments: [segment]))
      #expect(transcript.lines().text(includingTimestamps: true) == "[0:00] כמה זמן? שעה.")
    }

    library.search(for: "זמן שעה")
    try await wait { library.searchResults?.entries.isEmpty == false }
    #expect(library.searchResults?.entries.first?.spoken?.count == 1)
    let lines = try #require(library.transcript(of: id))
      .lines(labelledBy: library.labelling(of: id))
    #expect(TranscriptSearch(lines, typed: "זמן שעה").currentStart?.line == 0)
  }

  /// Guard hiding: it loses nothing, and holds after a restart as it does for timestamps.
  @Test func hidesAndShowsTheLabels() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: speakers)
    let id = try await addDetecting(recording("meeting"), to: library).id
    try await wait { !library.isUnderway }
    #expect(library.entries[0].options.includesSpeakers)

    library.includeSpeakers(false, in: id)
    for library in [library, openLibrary()] {
      #expect(!library.entries[0].options.includesSpeakers)
      #expect(library.entries[0].options.includesTimestamps)
      #expect(text(of: id, in: library) == labelled)
    }
    library.includeSpeakers(true, in: id)
    #expect(library.entries[0].options.includesSpeakers)
    #expect(speakers.searches.count == 1)
  }

  /// Guard what other models find later against taking the place of what the first ones did.
  @Test func keepsWhatEachPairOfModelsHeard() async throws {
    defer { removeRoot() }
    let first = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: first)
    let id = try await addDetecting(recording("meeting"), to: library).id
    try await wait { !library.isUnderway }

    // An app with other models shows what the first ones heard until they have been at it too.
    let second = FakeSpeakers(
      hearing: [SpeakerTurn(start: 0, end: 1, voice: 0)], models: "2")
    #expect(openLibrary(speakers: second).labelling(of: id)?.models == first.models)
    // Nothing detects the Speakers of a finished Entry again yet, so it is made to wait.
    let details = root.appending(path: "Library/Entries/\(id.uuidString)/details.json")
    let waiting = try String(contentsOf: details, encoding: .utf8)
      .replacing(#""state":"finished""#, with: #""state":"waiting""#)
    try Data(waiting.utf8).write(to: details)
    let updated = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: second)
    _ = openUnsaved(beside: updated)
    try await wait { !updated.isUnderway }

    #expect(updated.labelling(of: id)?.models == second.models)
    #expect(updated.labelling(of: id)?.turns.count == 1)
    let former = openLibrary(speakers: first).labelling(of: id)
    #expect(former?.isSameDetection(as: Labelling(models: first.models, turns: turns)) == true)
  }

  /// Guard an Entry of the version before there were Speakers.
  @Test func readsAnEntryFromBeforeThereWereSpeakers() throws {
    defer { removeRoot() }
    let id = try saveEntryOfTheFirstVersion()
    let library = openLibrary()
    #expect(!library.entries[0].options.detectsSpeakers)
    #expect(library.entries[0].options.includesSpeakers)
    #expect(library.entries[0].speakers == nil)
    #expect(library.labelling(of: id) == nil)
  }

  // MARK: - While it runs

  /// Guard the wait: the text is there to read, and safe, while the Entry still counts as
  /// underway, for the background task too.
  @Test func hasTheTextWhileSpeakersAreDetected() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns, reporting: [0.5], holding: true)
    let (library, id) = try await openDetecting(with: speakers)
    let task = scheduler.launch()
    try await wait { library.entries[0].progress > 0.5 }

    let entry = library.entries[0]
    #expect(entry.state == .finished)
    #expect(entry.openingLine == "בוקר טוב מה שלומך?")
    #expect(entry.isUnderway)
    #expect(entry.isRunning)
    #expect(entry.standing == nil)
    #expect(entry.speakers?.standing == .detectingSpeakers)
    #expect(entry.stateText == "Detecting speakers \(entry.progressText)")
    #expect(entry.liveText == LiveText())
    #expect(library.isUnderway)
    #expect(library.aheadCount == 1)
    #expect(text(of: id, in: library) == transcript.text(includingTimestamps: false))
    #expect(task.completions.isEmpty)
    #expect(task.progress.fractionCompleted < 1)

    speakers.letThrough()
    try await wait { !library.isUnderway }
    #expect(library.entries[0].stateText == nil)
    #expect(text(of: id, in: library) == labelled)
    #expect(task.completions == [true])
  }

  /// Guard "finished means finished": nothing of the next one is heard before the first has its
  /// labels.
  @Test func labelsOneBeforeTheNextStarts() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let speakers = FakeSpeakers(hearing: turns, holding: true)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    let folder = try library.makeFolder(named: "Work", in: nil)
    let first = await library.add(
      try recording("first", level: 0.1), to: folder, options: detecting)
    _ = try await addDetecting(recording("second", level: 0.2), to: library)
    try await wait { speakers.searches == [0.1] }

    #expect(levelsHeard(by: recognizer) == [0.1])
    #expect(library.entries[0].state == .waiting)
    #expect(library.folder(folder)?.runningCount == 1)
    speakers.letThrough()
    try await wait { speakers.searches == [0.1, 0.2] }
    guard case .added(let entry) = first else { return }
    #expect(text(of: entry.id, in: library) == labelled)
    speakers.letThrough()
    try await wait { !library.isUnderway && speakers.requests.last == .release }
    // In memory for both, and not loaded anew.
    #expect(speakers.requests == [.search(0.1), .search(0.2), .release])
  }

  /// Guard the memory of the phone: the models are let go of also when the next one, for which they
  /// were kept, cannot have its text.
  @Test func releasesTheModelsWhenTheNextOneFails() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let line = Line<FakeRecognizer>(speakers: speakers) {
      throw TranscriptionFailure.modelUnavailable
    }
    let request = SpeakerRequest(isOn: true)
    let labelled = line.transcribe(
      try recording("saved", level: 0.1), .atEnd, for: .screen, speakers: request,
      knowing: transcript)
    let failed = line.transcribe(
      try recording("new", level: 0.2), .atEnd, for: .screen, speakers: request)
    _ = await labelled.ending
    _ = await failed.ending
    try await wait { speakers.requests.last == .release }
    #expect(speakers.requests == [.search(0.1), .release])
  }

  // MARK: - When it doesn't finish

  /// Guard an hour of work against an engine that brings down the app: the text is on disk before
  /// the engine is asked for anything, however busy the main actor is.
  @Test func savesTheTextBeforeTheEngineBegins() async throws {
    defer { removeRoot() }
    let entries = root.appending(path: "Library/Entries")
    let isSaved = OSAllocatedUnfairLock<Bool?>(initialState: nil)
    let speakers = FakeSpeakers(
      hearing: turns,
      onSearch: {
        let files = FileManager.default.enumerator(at: entries, includingPropertiesForKeys: nil)?
          .compactMap { $0 as? URL }
        isSaved.withLock {
          $0 = files?.contains {
            $0.pathExtension == "json" && $0.pathComponents.contains("Transcripts")
          }
        }
      })
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    _ = try await addDetecting(recording("meeting"), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    recognizer.letFirstBlockThrough()
    // Keep the main actor busy for longer than the rest of the text takes.
    for _ in 0..<200 where speakers.searches.isEmpty { usleep(1000) }
    try await wait { !library.isUnderway }
    #expect(isSaved.withLock { $0 } == true)
  }

  /// Guard an app that is closed after the labels were saved and before that was noted: they are
  /// there, so nothing is said to be missing, unless other models would be used by now.
  @Test(arguments: [true, false])
  func isDoneAtTheNextLaunchIfTheLabelsWereSaved(byTheSameModels isSame: Bool) async throws {
    defer { removeRoot() }
    let closed = openLibrary(
      hearing: FakeRecognizer(hearing: segments), speakers: FakeSpeakers(hearing: turns))
    let id = try await addDetecting(recording("meeting"), to: closed).id
    try await wait { !closed.isUnderway }
    let details = root.appending(path: "Library/Entries/\(id.uuidString)/details.json")
    let saved = try String(contentsOf: details, encoding: .utf8)
    let detecting = saved.replacing(#""speakers":"done""#, with: #""speakers":"detecting""#)
    #expect(detecting != saved)
    try Data(detecting.utf8).write(to: details)

    let speakers = FakeSpeakers(hearing: turns, models: isSame ? "1" : "2")
    for library in [openLibrary(speakers: speakers), openLibrary(speakers: speakers)] {
      #expect(try entry(id, in: library).speakers == (isSame ? .done : .interrupted))
      #expect(text(of: id, in: library) == labelled)
      #expect(!library.isUnderway)
    }
    #expect(speakers.requests.isEmpty)
  }

  /// Guard the text against whatever becomes of the Speakers, also after a restart.
  @Test(arguments: [SpeakerState.failed, .cancelled, .interrupted])
  func keepsTheTextWhenDetectionEndsAs(_ state: SpeakerState) async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns, failing: state == .failed, holding: true)
    let (library, id) = try await openDetecting(with: speakers)
    try await wait { speakers.searches.count == 1 }

    switch state {
    case .cancelled: library.cancel(id)
    case .interrupted: scheduler.launch().onExpiry?()
    default: speakers.letThrough()
    }
    // For the first two at once, whatever the engine is doing.
    if state == .failed { try await wait { !library.isUnderway } }
    for library in [library, openLibrary()] {
      let entry = library.entries[0]
      #expect(entry.state == .finished)
      #expect(entry.speakers == state)
      #expect(!entry.isUnderway)
      #expect(!entry.canBeTriedAgain)
      #expect(entry.speakers?.standing == (state == .cancelled ? nil : .speakersNotDetected))
      #expect(library.transcript(of: id) == transcript)
      #expect(library.labelling(of: id) == nil)
    }

    if state != .failed { speakers.letThrough() }
    let next = try await add(recording("next", level: 0.2), to: library)
    try await wait { self.state(of: next, in: library) == .finished }
    #expect(try entry(id, in: library).speakers == state)
    #expect(library.labelling(of: id) == nil)
  }

  /// Guard an engine that hears nobody although there are words, and an app without one.
  @Test(arguments: [true, false])
  func failsWhenNobodyIsHeard(withAnEngine hasEngine: Bool) async throws {
    defer { removeRoot() }
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: segments), speakers: hasEngine ? FakeSpeakers() : nil)
    let id = try await addDetecting(recording("meeting"), to: library).id
    try await wait { !library.isUnderway }
    #expect(library.entries[0].speakers == .failed)
    #expect(library.transcript(of: id) == transcript)
  }

  /// Guard a full phone: without its text a Recording is not finished, and is not searched for
  /// Speakers, and without the labels it still has its text.
  @Test(arguments: ["Transcripts", "Labellings"])
  func saysWhatCouldNotBeSaved(in folder: String) async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    let id = try await addDetecting(recording("meeting"), to: library).id
    for await _ in recognizer.firstBlockHeld { break }
    // A file where the folder has to be, so that nothing can be written there.
    try Data().write(to: root.appending(path: "Library/Entries/\(id.uuidString)/\(folder)"))
    recognizer.letFirstBlockThrough()
    try await wait { library.aheadCount == 0 }

    let hasText = folder == "Labellings"
    #expect(library.entries[0].state == (hasText ? .finished : .failed))
    #expect(library.entries[0].speakers == (hasText ? .failed : nil))
    #expect(library.transcript(of: id) == (hasText ? transcript : nil))
    #expect(speakers.searches.count == (hasText ? 1 : 0))
    #expect(!library.isUnderway)
  }

  /// Guard cancelling before the text is there, which discards it all as before.
  @Test func cancelsAllOfItWhileTheTextIsRecognized() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    let id = try await addDetecting(recording("meeting"), to: library).id
    for await _ in recognizer.firstBlockHeld { break }
    library.cancel(id)
    recognizer.letFirstBlockThrough()

    #expect(library.entries[0].state == .cancelled)
    #expect(library.entries[0].speakers == nil)
    #expect(library.transcript(of: id) == nil)
    library.tryAgain(id)
    try await wait { !library.isUnderway }
    #expect(text(of: id, in: library) == labelled)
  }

  /// Guard an app that is closed: one that was waiting gets its text and its labels at the next
  /// launch, and one whose Speakers were being detected, which may be what crashed it, does not.
  @Test func goesOnAtTheNextLaunchOnlyWithWhatWasWaiting() async throws {
    defer { removeRoot() }
    let held = FakeSpeakers(hearing: turns, holding: true)
    let (closed, running) = try await openDetecting(with: held)
    let waiting = try await addDetecting(recording("waiting", level: 0.2), to: closed).id
    try await wait { held.searches == [0.1] }

    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: speakers)
    #expect(try entry(running, in: library).speakers == .interrupted)
    #expect(try entry(waiting, in: library).state == .waiting)
    _ = openUnsaved(beside: library)
    try await wait { !library.isUnderway }

    #expect(speakers.searches == [0.2])
    #expect(text(of: waiting, in: library) == labelled)
    #expect(try entry(running, in: library).state == .finished)
    #expect(try entry(running, in: library).speakers == .interrupted)
    #expect(library.transcript(of: running) == transcript)
    // Only now, so that what was closed does not touch the files meanwhile.
    held.letThrough()
    held.letThrough()
    try await wait { !closed.isUnderway }
  }

  /// Guard deleting an Entry whose Speakers are being detected.
  @Test func deletesAnEntryWhoseSpeakersAreBeingDetected() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns, holding: true)
    let (library, id) = try await openDetecting(with: speakers)
    try await wait { speakers.searches.count == 1 }
    try library.delete(id)
    speakers.letThrough()
    try await wait { library.aheadCount == 0 && speakers.requests.last == .release }

    #expect(library.entries.isEmpty)
    #expect(try !filesKept().contains { $0.contains(id.uuidString) })
  }

  // MARK: - Recordings that are shared

  /// Guard the choice of the person on its way through the share sheet, and the labels on their
  /// way into the Library, where nothing is detected again.
  @Test func savesTheLabelsOfASharedRecording() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: speakers)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("meeting"), to: unsaved, options: detecting).id
    try await wait { isIdle(library, unsaved) }
    #expect(unsaved.recordings[0].speakers == .done)
    #expect(text(of: id, in: unsaved) == labelled)
    unsaved.includeSpeakers(false, in: id)

    let saved = try await save(id, of: unsaved)
    for library in [library, openLibrary()] {
      #expect(library.entries == [saved])
      #expect(saved.speakers == .done)
      #expect(!saved.options.includesSpeakers)
      #expect(text(of: id, in: library) == labelled)
    }
    #expect(speakers.searches.count == 1)
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard one that is saved while its Speakers are being detected: that goes on in the Entry.
  @Test func goesOnDetectingInTheEntryItIsSavedAs() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns, reporting: [0.5], holding: true)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: speakers)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("meeting"), to: unsaved, options: detecting).id
    try await wait { unsaved.recordings[0].progress > 0.5 }
    let running = unsaved.recordings[0]

    let saved = try await save(id, of: unsaved)
    #expect(saved.speakers == .detecting)
    #expect(saved.progress == running.progress)
    #expect(library.transcript(of: id) == transcript)
    speakers.letThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries[0].speakers == .done)
    #expect(text(of: id, in: library) == labelled)
    #expect(speakers.searches.count == 1)
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard the options of someone who adds the file of a Recording that was shared before it has
  /// its text: they are what counts, and it keeps its place.
  @Test(arguments: [true, false], [true, false])
  func goesByTheOptionsOfTheAddedFile(turnedOn isOn: Bool, whileItRuns isRunning: Bool)
    async throws
  {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: recognizer, speakers: speakers)
    let unsaved = openUnsaved(beside: library)
    if !isRunning { _ = try await add(recording("running", level: 0.1), to: library) }
    let shared = TranscriptionOptions(detectsSpeakers: !isOn)
    let id = try await share(recording("meeting", level: 0.2), to: unsaved, options: shared).id
    for await _ in recognizer.firstBlockHeld { break }
    let added = await library.add(
      try recording("same", level: 0.2), options: TranscriptionOptions(detectsSpeakers: isOn))
    guard case .added(let entry) = added else {
      Issue.record("Expected a new Entry, got \(added)")
      return
    }
    #expect(entry.id == id)
    recognizer.letFirstBlockThrough()
    try await wait { isIdle(library, unsaved) }

    #expect(speakers.searches == (isOn ? [0.2] : []))
    #expect((library.labelling(of: id) != nil) == isOn)
    #expect(startCount(of: recognizer) == (isRunning ? 1 : 2))
  }

  /// Guard an app that is closed before a shared Recording is listed, whose note has the choice.
  @Test func remembersTheChoiceForOneThatWasStillArriving() async throws {
    defer { removeRoot() }
    let closed = openUnsaved(beside: openLibraryWithoutAModel())
    let (file, options) = (try recording("meeting"), detecting)
    // It is brought in at once, and nothing more of it is done until this test lets go of the
    // main actor.
    closed.receive(file, options: options)
    let directory = root.appending(path: "Unsaved")
    let aside = root.appending(path: "Aside")
    try FileManager.default.copyItem(at: directory, to: aside)
    try await wait { closed.arrivalsUnderway == 0 }
    try FileManager.default.removeItem(at: directory)
    try FileManager.default.moveItem(at: aside, to: directory)

    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments), speakers: speakers)
    let unsaved = openUnsaved(beside: library)
    try await wait { unsaved.recordings.first?.speakers == .done }
    #expect(speakers.searches.count == 1)
  }

  // MARK: - Progress

  /// Guard the one bar: it never goes back, and is full only at the end of both.
  @Test func reportsOneFractionForTheTextAndTheSpeakers() async throws {
    defer { removeRoot() }
    let line = Line(speakers: FakeSpeakers(hearing: turns, reporting: [0, 0.4, 0.3, 0.9])) {
      [segments] in Transcriber(recognizer: FakeRecognizer(hearing: segments))
    }
    // A shortcut gets every update.
    let work = line.transcribe(
      try recording("meeting", seconds: 3), .atEnd, for: .shortcut,
      speakers: SpeakerRequest(isOn: true))
    var text: [Double] = []
    var detection: [Double] = []
    for await update in work.updates {
      if update.transcript == nil {
        text.append(update.fraction)
      } else {
        #expect(update.transcript == transcript)
        detection.append(update.fraction)
      }
    }

    #expect(text.count == 3)
    #expect(detection.count == 5)
    let all = text + detection
    #expect(all == all.sorted())
    #expect(text[0] > 0)
    #expect(try #require(text.last) < 0.5)
    #expect(try #require(detection.last) < 1)
    guard case .finished(let transcribed) = await work.ending else {
      Issue.record("Expected it to finish")
      return
    }
    #expect(transcribed.transcript == transcript)
    guard case .found(let labelling) = transcribed.speakers else {
      Issue.record("Expected Speakers")
      return
    }
    #expect(labelling.turns == turns)
  }

  /// Guard a change of mind while the text is recognized: the bar goes on from where it is and
  /// still leaves room for what is to come.
  @Test func goesOnFromTheSameFractionWhenSpeakersAreAskedForLate() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingSecondBlock: true)
    let line = Line(speakers: FakeSpeakers(hearing: turns, reporting: [0.5])) {
      Transcriber(recognizer: recognizer)
    }
    let speakers = SpeakerRequest()
    let work = line.transcribe(
      try recording("meeting", seconds: 4), .atEnd, for: .shortcut, speakers: speakers)
    var fractions: [Double] = []
    for await update in work.updates {
      fractions.append(update.fraction)
      if fractions.count == 1 {
        speakers.isOn = true
        recognizer.letSecondBlockThrough()
      }
    }
    #expect(fractions[0] == 0.25)
    #expect(fractions == fractions.sorted())
    let before = fractions[fractions.count - 3]
    #expect(before < 0.5)
    #expect(fractions.last.map { $0 > before && $0 < 1 } == true)
  }
}
