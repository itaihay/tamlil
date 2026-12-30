import Foundation
import TamlilCore
import Testing

/// Specify a Recording that is not started: one that was shared, until the person has chosen its
/// options, and the Entry it becomes if it is saved before that.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var transcript: Transcript { Transcript(segments: segments) }

  private var withoutTimestamps: TranscriptionOptions {
    TranscriptionOptions(includesTimestamps: false)
  }

  /// Give whatever would start by itself the time to do so.
  private func waitForNothing() async throws {
    try await Task.sleep(for: .milliseconds(50))
  }

  /// Read the details of the Recording in `folder`, as they are on disk.
  private func details(in folder: String) throws -> [String: Any] {
    let data = try Data(contentsOf: root.appending(path: "\(folder)/details.json"))
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
  }

  // MARK: Sharing

  /// Guard the point of it all: nothing starts before the person says so, also after the app was
  /// closed, and nothing waits behind it.
  @Test func startsNothingWhenARecordingIsShared() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)

    let shared = try await shareOnly(recording("memo", seconds: 1.5), to: unsaved)
    try await waitForNothing()

    #expect(shared.length == 1.5)
    #expect(shared.tags.isEmpty)
    #expect(try details(in: "Unsaved/Recordings/\(shared.id)")["formatVersion"] as? Int == 4)
    let reopened = openLibrary(hearing: recognizer)
    for (library, unsaved) in [(library, unsaved), (reopened, openUnsaved(beside: reopened))] {
      try await waitForNothing()
      let shared = try recording(shared.id, in: unsaved)
      #expect(shared.state == .notStarted)
      #expect(shared.stateText == "Not started")
      #expect(shared.standing == .notStarted)
      #expect(!shared.isUnderway)
      #expect(!shared.canBeTriedAgain)
      #expect(!shared.canBeSummarized)
      #expect(shared.canBeSaved)
      #expect(unsaved.audio(of: shared.id) != nil)
      #expect(library.aheadCount == 0)
    }
    #expect(recognizer.requests.isEmpty)
    #expect(scheduler.withdrawals == 0)
  }

  /// Guard what is chosen for it, which is what it goes by, also when the app is closed before its
  /// turn. It goes behind all that is waiting, however long it has been there.
  @Test(arguments: [false, true])
  func startsWithWhatWasChosen(afterARestart isRestarted: Bool) async throws {
    defer { removeRoot() }
    var recognizer = FakeRecognizer(hearing: segments)
    let speakers = FakeSpeakers(hearing: [])
    var library =
      isRestarted
      ? openLibraryWithoutAModel() : openLibrary(hearing: recognizer, speakers: speakers)
    var unsaved = openUnsaved(beside: library)
    let tag = try library.makeTag(named: "Game", words: "ביהולדר")
    let former = try library.makeTag(named: "Former")
    let gone = try library.makeTag(named: "Gone")
    try library.removeTag(gone.id)
    let id = try await shareOnly(recording("shared", level: 0.1), to: unsaved).id
    try library.putTag(named: "Former", on: [id])
    #expect(try recording(id, in: unsaved).tags == [former])
    _ = try await add(recording("waiting", level: 0.2), to: library)

    let options = TranscriptionOptions(includesTimestamps: false, detectsSpeakers: true)
    unsaved.start(id, options: options, tags: [tag.id, gone.id])
    #expect(try recording(id, in: unsaved).state == .waiting)
    if isRestarted {
      recognizer = FakeRecognizer(hearing: segments)
      library = openLibrary(hearing: recognizer, speakers: speakers)
      unsaved = openUnsaved(beside: library)
    }
    try await wait { isIdle(library, unsaved) }

    let shared = try recording(id, in: unsaved)
    #expect(shared.state == .finished)
    #expect(shared.options == options)
    #expect(shared.tags == [tag])
    #expect(speakers.searches == [0.1])
    #expect(recordingsHeard(by: recognizer) == [0.2, 0.1])
    #expect(recognizer.wordsOfStreams == [[], ["ביהולדר"]])
    #expect(unsaved.transcript(of: id) == transcript)
  }

  /// Guard a second tap, and one that comes when it was dismissed or is over.
  @Test func startsOnlyOneThatIsNotStarted() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await shareOnly(recording("shared", level: 0.1), to: unsaved).id

    unsaved.tryAgain(id)
    unsaved.cancel(id)
    #expect(unsaved.recordings.map(\.state) == [.notStarted])
    unsaved.start(id, options: TranscriptionOptions(), tags: [])
    unsaved.start(id, options: withoutTimestamps, tags: [])
    try await wait { isIdle(library, unsaved) }
    unsaved.start(id, options: withoutTimestamps, tags: [])
    #expect(unsaved.recordings.map(\.state) == [.finished])
    #expect(unsaved.recordings.map(\.options) == [TranscriptionOptions()])
    try unsaved.dismiss(id)
    unsaved.start(id, options: TranscriptionOptions(), tags: [])

    #expect(startCount(of: recognizer) == 1)
    #expect(unsaved.recordings.isEmpty)
  }

  /// Guard trying again, which asks nothing: it goes by what was chosen the first time.
  @Test func triesAgainWithTheOptionsChosenBefore() async throws {
    defer { removeRoot() }
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: segments, failingFirstStream: true))
    let unsaved = openUnsaved(beside: library)
    let tag = try library.makeTag(named: "Game")
    let id = try await shareOnly(recording("shared"), to: unsaved).id
    unsaved.start(id, options: withoutTimestamps, tags: [tag.id])
    try await wait { unsaved.recordings[0].state == .failed }

    unsaved.tryAgain(id)
    #expect(unsaved.recordings[0].state == .waiting)
    try await wait { isIdle(library, unsaved) }

    #expect(unsaved.recordings[0].state == .finished)
    #expect(unsaved.recordings[0].options == withoutTimestamps)
    #expect(unsaved.recordings[0].tags == [tag])
  }

  /// Guard audio that is there and not started: it is what the person is led to, and it stays so.
  @Test(arguments: [false, true])
  func leadsToTheOneOfTheSameAudioThatIsNotStarted(savedBefore isSaved: Bool) async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let id = try await shareOnly(recording("memo"), to: unsaved).id
    if isSaved { _ = try await save(id, of: unsaved) }

    #expect(try await arrival(of: recording("again"), in: unsaved) == .kept(id))

    #expect(library.entries.map(\.state) == (isSaved ? [.notStarted] : []))
    #expect(unsaved.recordings.map(\.state) == (isSaved ? [] : [.notStarted]))
  }

  // MARK: Dismissing

  /// Guard a dismissal without a question, and that all at once are asked about with no text to
  /// lose. A question holds once one of them is started, which may be on its way to a text but has
  /// none.
  @Test func asksNothingBeforeDismissingOneThatIsNotStarted() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibraryWithoutAModel())
    let shared = try await shareOnly(recording("memo"), to: unsaved)
    #expect(shared.dismissal == nil)
    let all = try #require(unsaved.dismissalOfAll)
    #expect(all.explanation == "Its audio will be removed from Tamlil. This can't be undone.")
    unsaved.start(shared.id, options: TranscriptionOptions(), tags: [])
    #expect(all.holds(for: unsaved.recordings))

    try unsaved.dismiss(shared.id)

    #expect(unsaved.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
  }

  // MARK: Saving

  /// Guard saving, which is no way of asking for a Transcription: the Entry is not started, also
  /// after a restart, and is nothing its Folder tells of. It can be started from there.
  @Test func savesOneThatIsNotStartedWithoutStartingIt() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let work = try library.makeFolder(named: "Work", in: nil)
    let one = try library.makeTag(named: "One")
    let two = try library.makeTag(named: "Two")
    let id = try await shareOnly(recording("Team meeting"), to: unsaved).id
    try library.putTag(named: "One", on: [id])

    let saved = try await save(id, of: unsaved)
    try library.move(entries: [id], folders: [], to: work)
    // Something else that is added does not take it along.
    _ = try await addFinished("other", level: 0.1, to: library)

    #expect(saved.state == .notStarted)
    #expect(saved.stateText == "Not started")
    #expect(saved.standing == .notStarted)
    #expect(saved.tags == [one])
    #expect(!saved.canBeTriedAgain)
    #expect(!saved.canDetectSpeakers)
    #expect(try unsavedFiles().isEmpty)
    #expect(try details(in: "Library/Entries/\(id)")["formatVersion"] as? Int == 7)
    let reopened = openLibrary(hearing: recognizer)
    _ = openUnsaved(beside: reopened)
    try await waitForNothing()
    for library in [library, reopened] {
      #expect(try entry(id, in: library).state == .notStarted)
      let folder = try #require(library.folder(work))
      #expect(folder.entryCount == 1)
      #expect(!folder.isUnderway)
      #expect(!folder.hasProblem)
      #expect(!library.isUnderway)
    }
    #expect(startCount(of: recognizer) == 1)
    #expect(try await search(library, for: "Team").map(\.id) == [id])

    library.tryAgain(id)
    #expect(try entry(id, in: library).state == .notStarted)
    library.start(id, options: withoutTimestamps, tags: [two.id])
    try await wait { !library.isUnderway }

    let finished = try entry(id, in: library)
    #expect(finished.state == .finished)
    #expect(finished.options == withoutTimestamps)
    #expect(finished.tags == [two])
    #expect(library.transcript(of: id) == transcript)
    #expect(openLibraryWithoutAModel().entries.first { $0.id == id } == finished)
  }

  /// Guard the main page, where adding a file does ask for its Transcription: the one that was
  /// shared is saved and started, with what was chosen there.
  @Test func startsOneWhoseFileIsAdded() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let shared = try library.makeTag(named: "Shared")
    let added = try library.makeTag(named: "Added")
    let id = try await shareOnly(recording("shared", level: 0.1), to: unsaved).id
    try library.putTag(named: "Shared", on: [id])
    _ = try await add(recording("running", level: 0.2), to: library)
    let picked = try recording("picked", level: 0.1)

    let file = try await library.examine(picked)
    #expect(file.existing == nil)
    #expect(!library.hasTranscript(of: file))
    #expect(library.aheadCount(of: file) == 1)
    let addition = await library.add(picked, options: withoutTimestamps, tags: [added.id])

    #expect(addition == .added(try entry(id, in: library)))
    #expect(try entry(id, in: library).name == "picked")
    #expect(try entry(id, in: library).state == .waiting)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(try entry(id, in: library).options == withoutTimestamps)
    #expect(try entry(id, in: library).tags == [added, shared])
    #expect(recordingsHeard(by: recognizer) == [0.2, 0.1])
    #expect(library.transcript(of: id) == transcript)
    #expect(unsaved.recordings.isEmpty)
  }

  // MARK: After an update

  /// Guard what was waiting, running or cancelled when Tamlil was updated: it carries on as it
  /// would have before. The JSON is what the version before this one wrote, and must not be brought
  /// up to date with the code.
  @Test func readsTheFormatsOfBefore() async throws {
    defer { removeRoot() }
    func write(_ name: String, _ level: Float, _ state: String, to place: String) throws -> UUID {
      let id = UUID()
      let isEntry = place == "Library/Entries"
      let folder = root.appending(path: "\(place)/\(id.uuidString)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.moveItem(
        at: recording(name, level: level), to: folder.appending(path: "audio.wav"))
      let details = """
        {"formatVersion":\(isEntry ? 6 : 3),"name":"\(name)","dateAdded":\(8e8 + Double(level)),\
        "audioDigest":"\(name)","audioFile":"audio.wav",\(state),"includesTimestamps":false,\
        "length":0.5,"detectsSpeakers":false,"includesSpeakers":true,"tags":[]\
        \(isEntry ? "" : #","isUnreadable":false"#)}
        """
      try Data(details.utf8).write(to: folder.appending(path: "details.json"))
      return id
    }
    let entry = try write("entry", 0.1, #""state":"waiting","turn":2"#, to: "Library/Entries")
    let first = try write("first", 0.2, #""state":"waiting","turn":1"#, to: "Unsaved/Recordings")
    _ = try write("last", 0.3, #""state":"waiting","turn":3"#, to: "Unsaved/Recordings")
    _ = try write("running", 0.4, #""state":"transcribing""#, to: "Unsaved/Recordings")
    _ = try write("cancelled", 0.5, #""state":"cancelled""#, to: "Unsaved/Recordings")

    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.2, 0.1, 0.3])
    #expect(library.transcript(of: entry) == transcript)
    #expect(unsaved.transcript(of: first) == transcript)
    #expect(unsaved.recordings.map(\.name) == ["cancelled", "running", "last", "first"])
    #expect(
      unsaved.recordings.map(\.state) == [.cancelled, .interrupted, .finished, .finished])
    #expect(unsaved.recordings.allSatisfy { !$0.options.includesTimestamps })
    #expect(library.entries.map(\.options) == [withoutTimestamps])
  }
}
