import Foundation
import Testing

import TamlilCore

extension Library {
  /// Add `recording` with the options of someone who has not chosen any, for
  /// the tests that are about something else.
  func add(_ recording: URL) async -> Addition {
    await add(recording, options: TranscriptionOptions())
  }
}

/// Specify what becomes of the Recordings a person adds to the Library.
///
/// Closing and opening the app is a second Library made on the same directory.
///
/// The tests run one after another for the reason `TranscriberTests` gives:
/// some stall a thread of the concurrency pool inside the fake recognizer.
@MainActor
@Suite(.serialized) struct LibraryTests {
  /// A directory for one test, holding the Library and the files added to it.
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  /// What the Library asks for background tasks.
  let scheduler = FakeScheduler()

  let segments = [
    Segment(start: 0.1, end: 0.2, text: "בוקר טוב"),
    Segment(start: 0.3, end: 0.4, text: "מה שלומך?"),
  ]

  func removeRoot() { try? FileManager.default.removeItem(at: root) }

  /// Open the Library with a speech model that has loaded.
  func openLibrary(
    hearing recognizer: FakeRecognizer = FakeRecognizer(), model commit: String = "1",
    player: Player? = nil
  ) -> Library<FakeRecognizer> {
    Library(
      directory: root.appending(path: "Library"), model: modelID(commit),
      line: Line(scheduler: scheduler) { Transcriber(recognizer: recognizer) }, player: player)
  }

  /// Open the Library with a speech model that cannot be loaded, which leaves
  /// every Entry that is added waiting.
  func openLibraryWithoutAModel() -> Library<FakeRecognizer> {
    Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line(scheduler: scheduler) { throw TranscriptionFailure.modelUnavailable })
  }

  func modelID(_ commit: String) -> ModelID {
    ModelID(repository: "owner/model", commit: commit, variant: "int8")
  }

  /// Write a Recording named `name`, half a second long unless `seconds` says
  /// otherwise. Its every sample is `level`, so that a test can tell which
  /// Recording the recognizer heard.
  func recording(_ name: String, level: Float = 0.5, seconds: Double = 0.5) throws -> URL {
    let written = try writeRecording(
      channels: [[Float](repeating: level, count: Int(seconds * 16_000))], sampleRate: 16_000)
    return try rename(written, to: "\(name).wav")
  }

  /// Move `file` into the test's directory under another name.
  func rename(_ file: URL, to name: String) throws -> URL {
    let parent = root.appending(path: "Files")
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    let renamed = parent.appending(path: name)
    try FileManager.default.moveItem(at: file, to: renamed)
    return renamed
  }

  /// Add a Recording and return its new Entry.
  func add(_ recording: URL, to library: Library<FakeRecognizer>) async throws -> Entry {
    let addition = await library.add(recording)
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    return entry
  }

  func state(of entry: Entry, in library: Library<FakeRecognizer>) -> Entry.State? {
    library.entries.first { $0.id == entry.id }?.state
  }

  /// Wait until `condition` holds, giving up after a generous time.
  func wait(
    until condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
  ) async throws {
    let deadline = ContinuousClock.now + .seconds(10)
    while !condition() {
      try #require(
        ContinuousClock.now < deadline, "Gave up waiting", sourceLocation: sourceLocation)
      try await Task.sleep(for: .milliseconds(5))
    }
  }

  /// Return the levels of the Recordings `recognizer` heard, in order.
  func levelsHeard(by recognizer: FakeRecognizer) -> [Float] {
    recognizer.acceptedBlocks.compactMap(\.samples.first).filter { $0 != 0 }
  }

  /// Put a finished Entry named AUD-0001 on disk as the first version of the
  /// Library did, and return its id. The JSON is what that version wrote, and
  /// must not be brought up to date with the code.
  func saveEntryOfTheFirstVersion() throws -> UUID {
    let id = UUID()
    let folder = root.appending(path: "Library/Entries/\(id.uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let details = """
      {"formatVersion":1,"name":"AUD-0001","dateAdded":800000000,"audioDigest":"00",\
      "audioFile":"audio.wav","state":"finished"}
      """
    try Data(details.utf8).write(to: folder.appending(path: "details.json"))
    return id
  }

  /// Run `body` while nothing can be written about `entry`, or deleted of it,
  /// because its files are elsewhere.
  func withoutFiles(of entry: Entry, _ body: () throws -> Void) throws {
    let folder = root.appending(path: "Library/Entries/\(entry.id.uuidString)")
    let aside = root.appending(path: "Aside")
    try FileManager.default.moveItem(at: folder, to: aside)
    try body()
    try FileManager.default.moveItem(at: aside, to: folder)
  }

  /// Return every file the Library has on disk, whatever it is for.
  func filesKept() throws -> [String] {
    let directory = root.appending(path: "Library")
    return try FileManager.default.subpathsOfDirectory(atPath: directory.path).filter { path in
      var isDirectory: ObjCBool = false
      let file = directory.appending(path: path).path
      return FileManager.default.fileExists(atPath: file, isDirectory: &isDirectory)
        && !isDirectory.boolValue
    }
  }

  // MARK: Adding

  /// Guard the point of it all: a Recording that is added is transcribed
  /// without being asked for again, and can be read.
  @Test func transcribesAnAddedRecordingAndKeepsItsTranscript() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))

    let entry = try await add(recording("Team meeting"), to: library)
    #expect(entry.name == "Team meeting")
    #expect(entry.state == .waiting)
    try await wait { !library.isUnderway }

    #expect(state(of: entry, in: library) == .finished)
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard "No speech found.": silence finishes, with an empty Transcript.
  @Test func finishesARecordingWithNoSpeechInIt() async throws {
    defer { removeRoot() }
    let library = openLibrary()

    let entry = try await add(recording("silence"), to: library)
    try await wait { !library.isUnderway }

    #expect(state(of: entry, in: library) == .finished)
    #expect(library.transcript(of: entry.id) == Transcript(segments: []))
  }

  /// Guard the order of the list, also once it has been read back.
  @Test func listsTheNewestEntryFirst() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    for (index, name) in ["one", "two", "three"].enumerated() {
      _ = try await add(recording(name, level: Float(index + 1) / 10), to: library)
    }

    #expect(library.entries.map(\.name) == ["three", "two", "one"])
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard the copy: the original can go before its turn has even come.
  @Test func transcribesARecordingWhoseOriginalWasDeleted() async throws {
    defer { removeRoot() }
    let original = try recording("memo")
    let entry = try await add(original, to: openLibraryWithoutAModel())
    try FileManager.default.removeItem(at: original)

    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    try await wait { !library.isUnderway }

    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard against saving the same audio twice, whatever the file is called
  /// and however long ago it was added.
  @Test func answersWithTheExistingEntryForAFileAddedBefore() async throws {
    defer { removeRoot() }
    let original = try recording("memo")
    let entry = try await add(original, to: openLibraryWithoutAModel())
    let library = openLibraryWithoutAModel()

    #expect(await library.add(original) == .alreadySaved(entry))
    let renamed = try rename(original, to: "renamed.wav")
    #expect(await library.add(renamed) == .alreadySaved(entry))
    #expect(library.entries == [entry])
  }

  /// Guard two taps in quick succession, where neither addition would find the
  /// other's Entry if both ran at once.
  @Test func savesAFileOnceWhenItIsAddedTwiceAtTheSameTime() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let file = try recording("memo")

    async let first = library.add(file)
    async let second = library.add(file)
    _ = await (first, second)

    #expect(library.entries.count == 1)
  }

  /// Guard against dead Entries: a file that is not audio leaves nothing.
  @Test func savesNothingOfAFileThatIsNotAudio() async throws {
    defer { removeRoot() }
    let written = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data("not audio".utf8).write(to: written)
    let file = try rename(written, to: "notes.m4a")
    let library = openLibrary()

    #expect(await library.add(file) == .failed(.unreadableRecording))
    #expect(library.entries.isEmpty)
    #expect(openLibrary().entries.isEmpty)
  }

  /// Guard against half-saved Entries: when the copy cannot be made, the
  /// person is told and finds nothing. A file standing where the Library's
  /// directory should be is what prevents it here.
  @Test func savesNothingWhenTheFileCannotBeCopied() async throws {
    defer { removeRoot() }
    let file = try recording("memo")
    let obstacle = root.appending(path: "Library")
    try Data().write(to: obstacle)
    let library = openLibrary()

    #expect(await library.add(file) == .failed(.notSaved))
    #expect(library.entries.isEmpty)

    // Once there is room, the same file is not taken for one already saved.
    try? FileManager.default.removeItem(at: obstacle)
    #expect(openLibrary().entries.isEmpty)
    _ = try await add(file, to: library)
  }

  /// Guard the check made before the options are offered: it finds the Entry
  /// under any name, and by itself saves nothing.
  @Test func findsTheEntryHoldingAFileWithoutAddingIt() async throws {
    defer { removeRoot() }
    let original = try recording("memo", level: 0.1)
    let library = openLibraryWithoutAModel()
    #expect(try await library.examine(original).existing == nil)
    #expect(library.entries.isEmpty)

    let entry = try await add(original, to: library)
    let renamed = try rename(original, to: "renamed.wav")

    #expect(try await library.examine(renamed).existing == entry)
    let other = try recording("other", level: 0.2)
    #expect(try await library.examine(other).existing == nil)
    #expect(library.entries == [entry])
  }

  /// Guard a file picked again while it is still being copied.
  @Test func findsTheEntryOfAFileThatIsStillBeingAdded() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let file = try recording("memo")
    // Begun first, since both take their turns on the main actor.
    let addition = Task { await library.add(file) }
    let lookup = Task { try await library.examine(file) }

    let found = try await lookup.value.existing
    _ = await addition.value

    #expect(found != nil)
    #expect(found == library.entries.first)
  }

  // MARK: Saving with a Transcript

  /// Guard the button beside a shared Transcript: what is on screen is kept as
  /// it is, without being transcribed again or asking to run in the background.
  @Test func savesARecordingThatIsAlreadyTranscribedAsAFinishedEntry() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer()
    let library = openLibrary(hearing: recognizer)
    let file = try recording("Team meeting")

    let addition = await library.save(
      file, with: Transcript(segments: segments),
      options: TranscriptionOptions(includesTimestamps: false))

    let entry = try #require(library.entries.first)
    #expect(addition == .added(entry))
    #expect(entry.name == "Team meeting")
    #expect(entry.state == .finished)
    #expect(!entry.options.includesTimestamps)
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
    // Long enough for a Transcription to start, were there to be one.
    try await Task.sleep(for: .milliseconds(100))
    #expect(recognizer.requests.isEmpty)
    #expect(scheduler.requests == 0)

    // The held copy goes once the screen closes, and the Entry needs it no more.
    try FileManager.default.removeItem(at: file)
    let reopened = openLibraryWithoutAModel()
    #expect(reopened.entries == [entry])
    #expect(reopened.transcript(of: entry.id) == Transcript(segments: segments))
    #expect(try filesKept().count == 3)
  }

  /// Guard "No speech found.": it is a finished Transcript like any other, and
  /// its audio may be just what the person wants to keep.
  @Test func savesARecordingWithNoSpeechInIt() async throws {
    defer { removeRoot() }
    let library = openLibrary()

    _ = await library.save(
      try recording("silence"), with: Transcript(segments: []), options: TranscriptionOptions())

    let entry = try #require(library.entries.first)
    #expect(entry.state == .finished)
    #expect(library.transcript(of: entry.id) == Transcript(segments: []))
  }

  /// Guard against a second Entry for the same audio, and against changing the
  /// one there is, which here has yet to be transcribed.
  @Test func answersWithTheExistingEntryForATranscribedRecordingAddedBefore() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let original = try recording("memo")
    let entry = try await add(original, to: library)
    let shared = try rename(original, to: "shared.wav")

    let addition = await library.save(
      shared, with: Transcript(segments: segments),
      options: TranscriptionOptions(includesTimestamps: false))

    #expect(addition == .alreadySaved(entry))
    #expect(library.entries == [entry])
    #expect(library.transcript(of: entry.id) == nil)
  }

  /// Guard a Recording saved while the same file is still being added, where
  /// neither would find the other's Entry if both ran at once.
  @Test func savesARecordingOnceWhenItIsAlsoBeingAdded() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let file = try recording("memo")
    let transcript = Transcript(segments: segments)

    async let added = library.add(file)
    async let saved = library.save(file, with: transcript, options: TranscriptionOptions())
    _ = await (added, saved)

    #expect(library.entries.count == 1)
  }

  /// Guard the queue: an Entry saved as finished takes no turn in it.
  @Test func savesARecordingWithoutDisturbingTheQueue() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let second = try await add(recording("two", level: 0.2), to: library)

    _ = await library.save(
      try recording("shared", level: 0.3), with: Transcript(segments: segments),
      options: TranscriptionOptions())

    #expect(library.entries.map(\.state) == [.finished, .waiting, .transcribing])
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(library.entries.dropFirst().map(\.id) == [second.id, first.id])
    #expect(levelsHeard(by: recognizer) == [0.1, 0.2])
  }

  /// Guard against an Entry that says it is finished and has no Transcript:
  /// when the Transcript cannot be written, nothing is saved. A time that JSON
  /// has no way to express is what prevents it here.
  @Test func savesNothingWhenTheTranscriptCannotBeWritten() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let file = try recording("memo")
    let unwritable = Transcript(segments: [Segment(start: .nan, end: 1, text: "בוקר טוב")])

    let addition = await library.save(file, with: unwritable, options: TranscriptionOptions())

    #expect(addition == .failed(.notSaved))
    #expect(library.entries.isEmpty)
    #expect(try filesKept().isEmpty)

    // Trying again is not mistaken for a second time.
    _ = await library.save(
      file, with: Transcript(segments: segments), options: TranscriptionOptions())
    #expect(library.entries.map(\.state) == [.finished])
  }

  // MARK: Renaming

  /// Guard a new name: it shows at once, without the space around it, changes
  /// nothing else, and is still there after a restart.
  @Test func keepsANewNameAfterARestart() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let entry = try await add(recording("AUD-0001", level: 0.1), to: library)
    _ = try await add(recording("newer", level: 0.2), to: library)
    try await wait { !library.isUnderway }

    #expect(library.rename(entry.id, to: " \n Team meeting\n"))

    #expect(library.entries.map(\.name) == ["newer", "Team meeting"])
    #expect(library.entries.last?.dateAdded == entry.dateAdded)
    let reopened = openLibraryWithoutAModel()
    #expect(reopened.entries == library.entries)
    #expect(reopened.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard the queue: renaming the running Entry and a waiting one neither
  /// stops nor restarts either, and both names outlast their Transcriptions.
  @Test func renamesEntriesWithoutDisturbingTheirTranscriptions() async throws {
    defer { removeRoot() }
    let live = LiveText(segments: [segments[0]])
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [live], holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1, seconds: 2), to: library)
    let second = try await add(recording("two", level: 0.2), to: library)
    try await wait { library.entries.last?.liveText == live }

    #expect(library.rename(first.id, to: "Running"))
    #expect(library.rename(second.id, to: "Waiting"))

    #expect(library.entries.map(\.name) == ["Waiting", "Running"])
    #expect(library.entries.map(\.state) == [.waiting, .transcribing])
    #expect(library.entries.last?.liveText == live)
    #expect(library.entries.last?.progress == 0.5)
    recognizer.letSecondBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries.map(\.name) == ["Waiting", "Running"])
    #expect(library.entries.allSatisfy { $0.state == .finished })
    #expect(recognizer.requests.count { $0 == .start } == 2)
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard two Recordings that go by one name: the second is not refused.
  @Test func acceptsANameThatAnotherEntryHas() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let first = try await add(recording("one", level: 0.1), to: library)
    _ = try await add(recording("two", level: 0.2), to: library)

    #expect(library.rename(first.id, to: "two"))

    #expect(library.entries.map(\.name) == ["two", "two"])
  }

  /// Guard against an Entry with nothing to show for a name.
  @Test func keepsTheOldNameWhenTheNewOneIsBlank() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let entry = try await add(recording("memo"), to: library)

    #expect(!library.rename(entry.id, to: ""))
    #expect(!library.rename(entry.id, to: " \n "))

    #expect(library.entries == [entry])
  }

  /// Guard a renamed Entry against being saved twice: its file is still
  /// recognized, and the answer carries the name the person knows it by.
  @Test func answersWithTheNewNameForAFileAddedBeforeARename() async throws {
    defer { removeRoot() }
    let file = try recording("AUD-0001")
    let library = openLibraryWithoutAModel()
    let entry = try await add(file, to: library)
    #expect(library.rename(entry.id, to: "Team meeting"))

    guard case .alreadySaved(let existing) = await library.add(file) else {
      Issue.record("Expected the file to be recognized")
      return
    }

    #expect(existing.id == entry.id)
    #expect(existing.name == "Team meeting")
    #expect(library.entries.count == 1)
  }

  /// Guard a rename that cannot be written: the old name stays, on screen and
  /// on disk. Moving the Library's directory away is what prevents it here.
  @Test func keepsTheOldNameWhenTheNewOneCannotBeWritten() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let entry = try await add(recording("memo"), to: library)
    let directory = root.appending(path: "Library")
    let elsewhere = root.appending(path: "Elsewhere")
    try FileManager.default.moveItem(at: directory, to: elsewhere)

    #expect(!library.rename(entry.id, to: "Team meeting"))

    #expect(library.entries == [entry])
    try FileManager.default.moveItem(at: elsewhere, to: directory)
    #expect(openLibraryWithoutAModel().entries == [entry])
  }

  /// Guard what is already on people's phones: an Entry written before Entries
  /// could be renamed still opens and takes a new name.
  @Test func renamesAnEntrySavedByAnEarlierVersion() throws {
    defer { removeRoot() }
    let id = try saveEntryOfTheFirstVersion()
    let library = openLibraryWithoutAModel()
    #expect(library.entries.map(\.name) == ["AUD-0001"])

    #expect(library.rename(id, to: "Team meeting"))

    let reopened = openLibraryWithoutAModel()
    #expect(reopened.entries.map(\.name) == ["Team meeting"])
    #expect(reopened.entries.map(\.state) == [.finished])
  }

  // MARK: Options

  /// Guard the choice made when adding: it stays with its own Entry, also
  /// after a restart, and is timestamps when none was made.
  @Test func keepsTheOptionsChosenForEachEntry() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let plain = try recording("plain", level: 0.1)
    _ = await library.add(plain, options: TranscriptionOptions(includesTimestamps: false))
    _ = try await add(recording("timed", level: 0.2), to: library)

    #expect(library.entries.map(\.options.includesTimestamps) == [true, false])
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard the name and the options against each other: changing either leaves
  /// the other as it was, also on disk.
  @Test func keepsTheOptionsOfARenamedEntry() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let entry = try await add(recording("memo"), to: library)

    library.includeTimestamps(false, in: entry.id)
    #expect(library.rename(entry.id, to: "Team meeting"))
    #expect(library.entries.first?.options.includesTimestamps == false)
    #expect(openLibraryWithoutAModel().entries == library.entries)

    library.includeTimestamps(true, in: entry.id)
    #expect(library.entries.first?.name == "Team meeting")
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard the switch on a finished Transcript: it is remembered, and changes
  /// how the Transcript is shown without making it again.
  @Test func showsOrHidesTimestampsOfAFinishedEntryWithoutTranscribingAgain() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let entry = try await add(recording("memo"), to: library)
    try await wait { !library.isUnderway }

    library.includeTimestamps(false, in: entry.id)
    #expect(library.entries.first?.options.includesTimestamps == false)
    #expect(state(of: entry, in: library) == .finished)

    let reopened = openLibraryWithoutAModel()
    #expect(reopened.entries.first?.options.includesTimestamps == false)
    #expect(reopened.transcript(of: entry.id) == Transcript(segments: segments))
    reopened.includeTimestamps(true, in: entry.id)
    #expect(openLibraryWithoutAModel().entries.first?.options.includesTimestamps == true)
    #expect(recognizer.requests.count { $0 == .start } == 1)
  }

  /// Guard the Entries of the first version of the Library, which always
  /// showed timestamps and wrote nothing about them.
  @Test func showsTimestampsForAnEntrySavedBeforeThereWereOptions() throws {
    defer { removeRoot() }
    _ = try saveEntryOfTheFirstVersion()
    let library = openLibraryWithoutAModel()
    let entry = try #require(library.entries.first)
    #expect(entry.options.includesTimestamps)

    library.includeTimestamps(false, in: entry.id)
    #expect(openLibraryWithoutAModel().entries.first?.options.includesTimestamps == false)
  }

  // MARK: The queue

  /// Guard one at a time, in the order added, with only the running Entry
  /// shown as being transcribed.
  @Test func transcribesEntriesOneAtATimeInTheOrderTheyWereAdded() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let second = try await add(recording("two", level: 0.2), to: library)
    let third = try await add(recording("three", level: 0.3), to: library)

    #expect(state(of: first, in: library) == .transcribing)
    #expect(state(of: second, in: library) == .waiting)
    #expect(state(of: third, in: library) == .waiting)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(levelsHeard(by: recognizer) == [0.1, 0.2, 0.3])
    #expect(library.entries.allSatisfy { $0.state == .finished })
  }

  /// Guard the queue against one bad Recording, which fails and is passed.
  @Test func movesOnAfterAFailure() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, failingFirstStream: true)
    let library = openLibrary(hearing: recognizer)

    let first = try await add(recording("one", level: 0.1), to: library)
    let second = try await add(recording("two", level: 0.2), to: library)
    try await wait { !library.isUnderway }

    #expect(state(of: first, in: library) == .failed)
    #expect(library.transcript(of: first.id) == nil)
    #expect(state(of: second, in: library) == .finished)
  }

  /// Guard the words of the states there are to look at, and that a finished Entry
  /// has none.
  @Test func saysWhereATranscriptionStandsUntilItIsFinished() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(
      holdingFirstBlock: true, holdingSecondBlock: true, failingFirstStream: true)
    let library = openLibrary(hearing: recognizer)
    func text(of entry: Entry) -> String? {
      library.entries.first { $0.id == entry.id }?.stateText
    }
    let failing = try await add(recording("one", level: 0.1), to: library)
    try await wait { text(of: failing) == "Failed" }

    // Of two Blocks, so that it is held halfway.
    let running = try await add(recording("two", level: 0.2, seconds: 2), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let last = try await add(recording("three", level: 0.3), to: library)
    #expect(text(of: running) == "Running 0%")
    #expect(text(of: last) == "Waiting")
    recognizer.letFirstBlockThrough()
    try await wait { text(of: running) == "Running 50%" }

    library.cancel(last.id)
    #expect(text(of: last) == "Cancelled")
    let reopened = openLibraryWithoutAModel()
    #expect(reopened.entries.map(\.stateText) == ["Cancelled", "Interrupted", "Failed"])

    recognizer.letSecondBlockThrough()
    try await wait { !library.isUnderway }
    #expect(state(of: running, in: library) == .finished)
    #expect(text(of: running) == nil)
  }

  /// Guard Cancel on the running Entry: it shows at once, leaves no text, and
  /// lets the next one start.
  @Test func cancelsTheRunningEntryAndMovesOn() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let second = try await add(recording("two", level: 0.2), to: library)

    library.cancel(first.id)
    #expect(state(of: first, in: library) == .cancelled)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(state(of: first, in: library) == .cancelled)
    #expect(library.transcript(of: first.id) == nil)
    #expect(state(of: second, in: library) == .finished)
  }

  /// Guard Cancel on a waiting Entry: its turn is skipped, for good.
  @Test func skipsAnEntryCancelledWhileItWaits() async throws {
    defer { removeRoot() }
    let closed = openLibraryWithoutAModel()
    let first = try await add(recording("one", level: 0.1), to: closed)
    _ = try await add(recording("two", level: 0.2), to: closed)
    closed.cancel(first.id)

    let recognizer = FakeRecognizer()
    let library = openLibrary(hearing: recognizer)
    try await wait { !library.isUnderway }

    #expect(state(of: first, in: library) == .cancelled)
    #expect(levelsHeard(by: recognizer) == [0.2])
  }

  /// Guard Try Again: ahead of those waiting, the latest first, and without
  /// stopping the one that is running.
  @Test func putsEntriesTriedAgainAtTheFrontLatestFirst() async throws {
    defer { removeRoot() }
    let closed = openLibraryWithoutAModel()
    let first = try await add(recording("one", level: 0.1), to: closed)
    let second = try await add(recording("two", level: 0.2), to: closed)
    closed.cancel(first.id)
    closed.cancel(second.id)
    _ = try await add(recording("three", level: 0.3), to: closed)
    _ = try await add(recording("four", level: 0.4), to: closed)

    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    for await _ in recognizer.firstBlockHeld { break }
    library.tryAgain(first.id)
    library.tryAgain(second.id)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(levelsHeard(by: recognizer) == [0.3, 0.2, 0.1, 0.4])
  }

  /// Guard Try Again pressed before the cancelled Transcription has let go:
  /// its late ending must not be taken for that of the new one.
  @Test func triesAgainAnEntryWhoseCancelledTranscriptionIsStillEnding() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let entry = try await add(recording("memo"), to: library)
    for await _ in recognizer.firstBlockHeld { break }

    library.cancel(entry.id)
    library.tryAgain(entry.id)
    #expect(state(of: entry, in: library) == .waiting)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(state(of: entry, in: library) == .finished)
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard against a second Transcript from the same model: a finished Entry
  /// is not transcribed again.
  @Test func leavesAFinishedEntryAlone() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let entry = try await add(recording("memo"), to: library)
    try await wait { !library.isUnderway }

    library.tryAgain(entry.id)
    library.cancel(entry.id)
    // Long enough for a second Transcription to start, were there to be one.
    try await Task.sleep(for: .milliseconds(100))

    #expect(state(of: entry, in: library) == .finished)
    #expect(recognizer.requests.count { $0 == .start } == 1)
  }

  // MARK: Deleting

  /// Guard what deleting is for: the Entry and its Transcript are gone, now and
  /// after a restart, and none of its files goes on taking up space.
  @Test func deletesAFinishedEntryWithEverythingKeptOfIt() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let entry = try await add(recording("memo"), to: library)
    try await wait { !library.isUnderway }

    try library.delete(entry.id)

    #expect(library.entries.isEmpty)
    #expect(library.transcript(of: entry.id) == nil)
    #expect(try filesKept().isEmpty)
    #expect(openLibraryWithoutAModel().entries.isEmpty)
  }

  /// Guard the queue against a deleted Entry that was waiting: its turn is
  /// skipped, and the others are left as they are.
  @Test func skipsAnEntryDeletedWhileItWaits() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let second = try await add(recording("two", level: 0.2), to: library)
    let third = try await add(recording("three", level: 0.3), to: library)

    try library.delete(second.id)
    #expect(state(of: first, in: library) == .transcribing)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries.map(\.id) == [third.id, first.id])
    #expect(library.entries.allSatisfy { $0.state == .finished })
    #expect(levelsHeard(by: recognizer) == [0.1, 0.3])
  }

  /// Guard deleting the running Entry: its Transcription stops without
  /// bringing it back, and lets the next one start.
  @Test func deletesTheRunningEntryAndMovesOn() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let second = try await add(recording("two", level: 0.2), to: library)

    try library.delete(first.id)
    #expect(library.entries.map(\.id) == [second.id])
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries.map(\.id) == [second.id])
    #expect(state(of: second, in: library) == .finished)
    #expect(library.transcript(of: first.id) == nil)
    // Stopped, rather than heard to its end: only the second was.
    #expect(recognizer.requests.count { $0 == .finish } == 1)
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard against staying awake for nothing: the background task lasts while
  /// another Entry needs it, and ends with the last one deleted.
  @Test func letsGoOfTheBackgroundOnceEveryEntryUnderwayIsDeleted() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let task = scheduler.launch()
    let second = try await add(recording("two", level: 0.2), to: library)

    try library.delete(first.id)
    #expect(task.completions.isEmpty)
    try library.delete(second.id)
    #expect(task.completions.count == 1)
    #expect(!library.isUnderway)
    recognizer.letFirstBlockThrough()
  }

  /// Guard a change of mind: the same file is new again, even while the
  /// Transcription of the deleted Entry has yet to let go.
  @Test func addsAFileAgainOnceItsEntryIsDeleted() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let file = try recording("memo")
    let deleted = try await add(file, to: library)
    for await _ in recognizer.firstBlockHeld { break }

    try library.delete(deleted.id)
    let entry = try await add(file, to: library)
    #expect(entry.id != deleted.id)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries.map(\.id) == [entry.id])
    #expect(state(of: entry, in: library) == .finished)
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard an Entry deleted while its rename dialog is open: saving the name
  /// neither works nor brings anything of it back.
  @Test func doesNotRenameADeletedEntry() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let entry = try await add(recording("memo"), to: library)
    try library.delete(entry.id)

    #expect(!library.rename(entry.id, to: "Team meeting"))

    #expect(library.entries.isEmpty)
    #expect(try filesKept().isEmpty)
  }

  /// Guard against a deletion by halves: when the files cannot be removed, the
  /// person is told, and the Entry and its Transcription are as before. A file
  /// standing where the Library's directory should be is what prevents it here.
  @Test func leavesAnEntryThatCannotBeDeletedAsItWas() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let entry = try await add(recording("memo"), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let directory = root.appending(path: "Library")
    let aside = root.appending(path: "Aside")
    try FileManager.default.moveItem(at: directory, to: aside)
    try Data().write(to: directory)

    #expect(throws: (any Error).self) { try library.delete(entry.id) }
    #expect(state(of: entry, in: library) == .transcribing)

    try FileManager.default.removeItem(at: directory)
    try FileManager.default.moveItem(at: aside, to: directory)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(state(of: entry, in: library) == .finished)
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  // MARK: Searching

  /// Save a Recording named `name` in which `lines` were spoken, a second each.
  func save(
    _ name: String, saying lines: String..., in library: Library<FakeRecognizer>
  ) async throws {
    // Any level will do that no other Recording of the test has.
    let level = Float(library.entries.count + 1) / 100
    let spoken = lines.enumerated().map {
      Segment(start: Double($0.offset), end: Double($0.offset) + 1, text: $0.element)
    }
    let addition = await library.save(
      try recording(name, level: level), with: Transcript(segments: spoken),
      options: TranscriptionOptions())
    guard case .added = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      return
    }
  }

  /// Search `library` for what was `typed`, in `place`, and return the
  /// Entries found once it is done.
  func search(
    _ library: Library<FakeRecognizer>, for typed: String, in place: Folder.ID? = nil,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async throws -> [FoundEntry] {
    library.search(for: typed, in: place)
    try await wait(
      until: { library.searchResults?.words.typed == typed }, sourceLocation: sourceLocation)
    return library.searchResults?.entries ?? []
  }

  /// Guard one row per Entry, newest first, with the line to recognize it by.
  @Test func findsEntriesByWhatWasSaidInThem() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("one", saying: "בוקר טוב", "דיברנו על הכסף", "ועל כספים", in: library)
    try await save("two", saying: "שום דבר", in: library)
    try await save("three", saying: "אין כסף", in: library)

    let found = try await search(library, for: "כסף")

    #expect(found.map(\.entry.name) == ["three", "one"])
    #expect(found.map(\.spoken?.count) == [1, 2])
    #expect(found.allSatisfy { $0.nameRanges.isEmpty })
    let first = try #require(found.last?.spoken)
    #expect(first.firstSegment == Segment(start: 1, end: 2, text: "דיברנו על הכסף"))
    #expect(first.firstSegment.text[first.range] == "כסף")
  }

  /// Guard the one field for both: names are searched along with what was said.
  @Test func findsEntriesByName() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("Call with Dana", saying: "שלום", in: library)
    try await save("Memo", saying: "Dana, שלום", in: library)

    let found = try await search(library, for: "dana")

    #expect(found.map(\.entry.name) == ["Memo", "Call with Dana"])
    #expect(found.map(\.spoken?.count) == [1, nil])
    #expect(found.map { found in found.nameRanges.map { found.entry.name[$0] } } == [[], ["Dana"]])
  }

  /// Guard what is said about the Matches, of one Entry and above the list of all.
  @Test func saysHowManyMatchesThereAre() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("one", saying: "דיברנו על הכסף", "ועל כספים", in: library)
    try await save("כסף", saying: "שום דבר", in: library)
    try await save("three", saying: "אין כסף", in: library)

    let found = try await search(library, for: "כסף")

    #expect(found.map(\.spoken?.countText) == ["1 match", nil, "2 matches"])
    #expect(library.searchResults?.matchCountText == "3 matches")
    #expect(library.searchResults?.spokenText == "3 recordings, 3 matches")
  }

  /// Guard that a person who does not see the list is told that there is none.
  @Test func saysAloudThatNothingWasFound() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("memo", saying: "שום דבר", in: library)

    _ = try await search(library, for: "אבטיח")

    #expect(library.searchResults?.spokenText == "Nothing found for \(quoted("אבטיח"))")
  }

  /// Guard Entries that are found by their names alone, over which "0 matches" would
  /// read as if nothing was found.
  @Test func saysNothingOfMatchesWhenTheWordsWereNotSpoken() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("memo", saying: "שום דבר", in: library)

    _ = try await search(library, for: "memo")

    #expect(library.searchResults?.entries.count == 1)
    #expect(library.searchResults?.matchCountText == nil)
  }

  /// Guard a sentence split by a pause: the line shown is where it begins.
  @Test func showsTheLineInWhichAPhraseBegins() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("memo", saying: "שלום, מה", "שלומך היום?", in: library)

    let found = try await search(library, for: "מה שלומך")

    let spoken = try #require(found.first?.spoken)
    #expect(spoken.count == 1)
    #expect(spoken.firstSegment.text == "שלום, מה")
    #expect(spoken.firstSegment.text[spoken.range] == "מה")
  }

  /// Guard Entries that have no Transcript, whatever the reason: they are found
  /// by name, and text recognized so far is not searched.
  @Test func findsEntriesWithoutATranscriptByNameAlone() async throws {
    defer { removeRoot() }
    let live = LiveText(segments: [Segment(start: 0, end: 1, text: "memo")])
    let recognizer = FakeRecognizer(reporting: [live], holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)
    let running = try await add(recording("memo running", level: 0.1, seconds: 2), to: library)
    _ = try await add(recording("other", level: 0.2), to: library)
    _ = try await add(recording("memo waiting", level: 0.3), to: library)
    let cancelled = try await add(recording("memo cancelled", level: 0.4), to: library)
    library.cancel(cancelled.id)
    try await wait { library.entries.last?.liveText == live }

    let found = try await search(library, for: "memo")

    #expect(found.map(\.entry.state) == [.cancelled, .waiting, .transcribing])
    #expect(found.allSatisfy { $0.spoken == nil })
    library.cancel(running.id)
    recognizer.letSecondBlockThrough()
  }

  /// Guard an Entry whose Transcription finishes during a search: it joins the
  /// results without another search.
  @Test func addsAnEntryToTheResultsOnceItsTranscriptMatches() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    _ = try await add(recording("memo"), to: library)
    #expect(try await search(library, for: "שלומך").isEmpty)

    recognizer.letFirstBlockThrough()
    try await wait { library.searchResults?.entries.first?.spoken?.count == 1 }

    #expect(library.searchResults?.entries.map(\.entry.state) == [.finished])
  }

  /// Guard a Recording that is saved with its Transcript during a search.
  @Test func addsASavedRecordingToTheResults() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    #expect(try await search(library, for: "שלום").isEmpty)

    try await save("memo", saying: "שלום", in: library)

    try await wait { library.searchResults?.entries.map(\.entry.name) == ["memo"] }
  }

  /// Guard the results against going out of date while they are on screen.
  @Test func followsRenamesAndDeletionsDuringASearch() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("one", saying: "שלום", in: library)
    try await save("two", saying: "שלום", in: library)
    try await save("three", saying: "בוקר טוב", in: library)
    let ids = library.entries.map(\.id)
    #expect(try await search(library, for: "שלום").count == 2)

    #expect(library.rename(ids[0], to: "אומר שלום"))
    try library.delete(ids[1])

    let found = try #require(library.searchResults?.entries)
    #expect(found.map(\.entry.name) == ["אומר שלום", "one"])
    #expect(found.map { found in found.nameRanges.map { found.entry.name[$0] } } == [["שלום"], []])
  }

  /// Guard typing on: whatever was searched for last is what is found, and
  /// nothing of the searches it replaced shows up later.
  @Test func answersForTheWordsTypedLast() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("one", saying: "שלום", in: library)
    try await save("two", saying: "שלומך", in: library)

    for typed in ["ש", "שלו", "שלום"] { library.search(for: typed) }
    let found = try await search(library, for: "שלומך")
    #expect(found.map(\.entry.name) == ["two"])
    try await Task.sleep(for: .milliseconds(50))

    #expect(library.searchResults?.words.typed == "שלומך")
  }

  /// Guard clearing the field, also while a search is still going.
  @Test(arguments: ["", " ", "?"])
  func endsTheSearchWhenNothingIsTyped(typed: String) async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("memo", saying: "שלום", in: library)
    #expect(!library.isSearching)
    _ = try await search(library, for: "שלום")
    #expect(library.isSearching)

    library.search(for: "בוקר")
    library.search(for: typed)

    #expect(!library.isSearching)
    #expect(library.searchResults == nil)
    try await Task.sleep(for: .milliseconds(50))
    #expect(library.searchResults == nil)
  }

  /// Guard “nothing found”, which has to be told from a search still going.
  @Test func answersWithNoEntriesWhenNothingIsFound() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("memo", saying: "שלום", in: library)

    #expect(try await search(library, for: "להתראות").isEmpty)
    #expect(library.searchResults != nil)
  }

  /// Guard the rest of the Library against one damaged Transcript, whose own
  /// Entry is still found by name.
  @Test func searchesTheRestWhenATranscriptCannotBeRead() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try await save("memo one", saying: "memo", in: library)
    try await save("memo two", saying: "memo", in: library)
    let damaged = try #require(library.entries.first)
    let kept = try #require(
      filesKept().first { $0.contains(damaged.id.uuidString) && $0.contains("Transcripts") })
    try Data("{".utf8).write(to: root.appending(path: "Library").appending(path: kept))

    let found = try await search(library, for: "memo")

    #expect(found.map(\.entry.name) == ["memo two", "memo one"])
    #expect(found.map(\.spoken?.count) == [nil, 1])
  }

  /// Guard a search after a restart, also once the app carries a newer model:
  /// what is searched is the Transcript the Entry shows.
  @Test func searchesTranscriptsOfAnEarlierModelAfterARestart() async throws {
    defer { removeRoot() }
    try await save("memo", saying: "שלום", in: openLibrary(model: "1"))

    let found = try await search(openLibrary(model: "2"), for: "שלום")

    #expect(found.map(\.spoken?.count) == [1])
  }

  // MARK: Live text

  /// Guard live text: the running Entry carries what has been recognized so
  /// far, until its Transcript takes the place of it.
  @Test func showsTheTextRecognizedSoFarUntilTheEntryFinishes() async throws {
    defer { removeRoot() }
    let live = LiveText(
      segments: [segments[0]], unfinished: Segment(start: 0.3, end: 0.3, text: "מה"))
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [live], holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)

    let entry = try await add(recording("memo", seconds: 2), to: library)
    #expect(entry.liveText == LiveText())
    try await wait { library.entries.first?.liveText == live }
    #expect(library.entries.first?.progress == 0.5)
    recognizer.letSecondBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries.first?.liveText == LiveText())
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard Cancel: the text recognized so far goes at once.
  @Test func dropsTheTextRecognizedSoFarWhenTheEntryIsCancelled() async throws {
    defer { removeRoot() }
    let live = LiveText(segments: [segments[0]])
    let recognizer = FakeRecognizer(reporting: [live], holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)
    let entry = try await add(recording("memo", seconds: 2), to: library)
    try await wait { library.entries.first?.liveText == live }

    library.cancel(entry.id)
    #expect(library.entries.first?.liveText == LiveText())
    recognizer.letSecondBlockThrough()
  }

  // MARK: Leaving the app

  /// Guard the queue in the background: one task lasts until every Entry has
  /// had its turn.
  @Test func holdsOneBackgroundTaskUntilTheQueueIsEmpty() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    _ = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let task = scheduler.launch()
    _ = try await add(recording("two", level: 0.2), to: library)
    #expect(task.completions.isEmpty)

    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries.allSatisfy { $0.state == .finished })
    #expect(scheduler.requests == 1)
    #expect(task.completions == [true])
  }

  /// Guard a task that the system ended: the running Entry is interrupted and
  /// can be tried again, and the one behind it keeps its turn.
  @Test func interruptsOnlyTheRunningEntryWhenTheSystemEndsTheTask() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let first = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let task = scheduler.launch()
    let second = try await add(recording("two", level: 0.2), to: library)

    task.onExpiry?()
    #expect(state(of: first, in: library) == .interrupted)
    #expect(state(of: second, in: library) == .waiting)
    #expect(task.completions == [false])
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(state(of: first, in: library) == .interrupted)
    #expect(library.transcript(of: first.id) == nil)
    #expect(state(of: second, in: library) == .finished)
  }

  /// Guard a refusal: Entries are transcribed all the same.
  @Test func transcribesWithoutABackgroundTask() async throws {
    defer { removeRoot() }
    scheduler.refuses = true
    let library = openLibrary()

    let entry = try await add(recording("memo"), to: library)
    try await wait { !library.isUnderway }

    #expect(state(of: entry, in: library) == .finished)
  }

  /// Guard against a task that nothing will ever end: without a speech model
  /// the Entries wait, but not in the background.
  @Test func letsGoOfTheBackgroundWithoutASpeechModel() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()

    _ = try await add(recording("memo"), to: library)
    try await wait { scheduler.withdrawals == 1 }

    #expect(library.isUnderway)
  }

  /// Guard Entries left waiting without a speech model: if a later try obtains it,
  /// they are transcribed too, in the order they were added.
  @Test func transcribesTheEntriesLeftWaitingOnceTheModelLoads() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer()
    var loads = 0
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line(scheduler: scheduler) {
        loads += 1
        if loads == 1 { throw TranscriptionFailure.modelUnavailable }
        return Transcriber(recognizer: recognizer)
      })
    _ = try await add(recording("one", level: 0.1), to: library)
    try await wait { scheduler.withdrawals == 1 }

    _ = try await add(recording("two", level: 0.2), to: library)
    try await wait { !library.isUnderway }

    #expect(levelsHeard(by: recognizer) == [0.1, 0.2])
  }

  // MARK: Closing and opening the app

  /// Guard what is kept: a finished Entry reads the same after a restart,
  /// even when the speech model cannot be loaded.
  @Test func readsATranscriptBackAfterARestart() async throws {
    defer { removeRoot() }
    let closed = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let entry = try await add(recording("memo"), to: closed)
    try await wait { !closed.isUnderway }

    let library = openLibraryWithoutAModel()

    #expect(library.entries == closed.entries)
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard what Speaker Detection needs of an Entry it is asked for later: the
  /// time of each word is still there after a restart.
  @Test func keepsTheTimeOfEachWordAfterARestart() async throws {
    defer { removeRoot() }
    let timed = [
      Segment(
        start: 0.1, end: 0.4, text: "בוקר טוב, דנה",
        words: [
          Word(start: 0.1, text: "בוקר"), Word(start: 0.2, text: " טוב,"),
          Word(start: 0.4, text: " דנה"),
        ])
    ]
    let closed = openLibrary(hearing: FakeRecognizer(hearing: timed))
    let entry = try await add(recording("memo"), to: closed)
    try await wait { !closed.isUnderway }

    let transcript = try #require(openLibraryWithoutAModel().transcript(of: entry.id))

    #expect(transcript == Transcript(segments: timed))
    #expect(transcript.hasWordTimes)
  }

  /// Guard what is already on people's phones: a Transcript saved before the
  /// time of each word was kept still reads the same, and says that it has none.
  @Test func readsATranscriptSavedBeforeWordsHadTimes() throws {
    defer { removeRoot() }
    let id = try saveEntryOfTheFirstVersion()
    let directory = root.appending(path: "Library/Entries/\(id.uuidString)/Transcripts")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // What that version wrote, not to be brought up to date with the code.
    let saved = """
      {"formatVersion":1,"model":{"repository":"owner/model","commit":"1","variant":"int8"},\
      "segments":[{"start":0.1,"end":0.2,"text":"בוקר טוב"},\
      {"start":0.3,"end":0.4,"text":"מה שלומך?"}]}
      """
    try Data(saved.utf8).write(to: directory.appending(path: "owner--model@1@int8.json"))

    let transcript = try #require(openLibraryWithoutAModel().transcript(of: id))

    #expect(transcript == Transcript(segments: segments))
    #expect(!transcript.hasWordTimes)
  }

  /// Guard a Transcript against the app being updated with a newer model.
  @Test func stillReadsATranscriptMadeByAnEarlierModel() async throws {
    defer { removeRoot() }
    let closed = openLibrary(hearing: FakeRecognizer(hearing: segments), model: "1")
    let entry = try await add(recording("memo"), to: closed)
    try await wait { !closed.isUnderway }

    let library = openLibrary(model: "2")

    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
  }

  /// Guard both halves of a restart: the Entry that was running is left until
  /// it is tried again, and those behind it continue in the same order.
  @Test func interruptsTheRunningEntryAndContinuesTheWaitingOnesAfterARestart() async throws {
    defer { removeRoot() }
    let held = FakeRecognizer(holdingFirstBlock: true)
    let closed = openLibrary(hearing: held)
    let first = try await add(recording("one", level: 0.1), to: closed)
    for await _ in held.firstBlockHeld { break }
    _ = try await add(recording("two", level: 0.2), to: closed)
    _ = try await add(recording("three", level: 0.3), to: closed)

    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    try await wait { !library.isUnderway }
    #expect(state(of: first, in: library) == .interrupted)
    #expect(levelsHeard(by: recognizer) == [0.2, 0.3])

    library.tryAgain(first.id)
    try await wait { !library.isUnderway }
    #expect(state(of: first, in: library) == .finished)
    #expect(library.transcript(of: first.id) == Transcript(segments: segments))

    // Only now, so that the Library that was closed does not touch the files
    // while the open one is being looked at.
    held.letFirstBlockThrough()
    try await wait { !closed.isUnderway }
  }
}
