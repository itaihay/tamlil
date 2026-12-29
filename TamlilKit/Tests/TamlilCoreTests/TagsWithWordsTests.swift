import Foundation
import Testing

@testable import TamlilCore

/// Specify the words of Tags, the Transcriptions they help, and the Tags of Recordings that are not
/// saved.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var tagsFile: URL { root.appending(path: "Library/Tags.json") }

  private func names(_ library: Library<FakeRecognizer>) -> [String] {
    library.tags.map(\.name)
  }

  private func words(of name: String, in library: Library<FakeRecognizer>) -> [String]? {
    library.tags.first { $0.name == name }.map { library.words(of: $0.id) }
  }

  // MARK: The list

  /// Guard a Tag that nothing has: it is there with its words, also after a restart, and can be
  /// picked, renamed and removed.
  @Test func keepsATagThatNothingHas() throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    #expect(library.isEmpty)
    let tag = try library.makeTag(named: " Dungeon ", words: "ביהולדר\n\n ביהולדר \nאינישיאטיב")
    #expect(!library.isEmpty)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(library) == ["Dungeon"])
      #expect(library.tags(alongside: []).map(\.name) == ["Dungeon"])
      #expect(library.words(of: tag.id) == ["ביהולדר", "אינישיאטיב"])
    }
    #expect(throws: TagFailure.nameTaken(tag)) { try library.makeTag(named: "dungeon") }

    let renamed = try #require(try library.renameTag(tag.id, to: "Campaign"))
    #expect(words(of: "Campaign", in: openLibraryWithoutAModel()) == ["ביהולדר", "אינישיאטיב"])
    try library.setWords("קוסם", of: renamed.id)
    #expect(words(of: "Campaign", in: openLibraryWithoutAModel()) == ["קוסם"])
    try library.setWords(" ", of: renamed.id)
    #expect(words(of: "Campaign", in: openLibraryWithoutAModel()) == [])

    try library.removeTag(renamed.id)
    #expect(library.isEmpty)
    #expect(openLibraryWithoutAModel().tags.isEmpty)
  }

  /// Guard the words of both when two Tags become one, and what a shortcut knows them by.
  @Test func joinsTheWordsOfTwoTags() throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let one = try library.makeTag(named: "One", words: "א\nב")
    let other = try library.makeTag(named: "Other", words: "ב\nג")
    let lastingID = try #require(library.lastingID(of: other.id))
    let formerID = try #require(library.lastingID(of: one.id))

    try library.renameTag(one.id, to: "Other", joining: true)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(library) == ["Other"])
      #expect(library.words(of: other.id) == ["ב", "ג", "א"])
      #expect(library.tag(withLastingID: lastingID)?.name == "Other")
      #expect(library.tag(withLastingID: formerID)?.name == "Other")
    }
    try library.renameTag(other.id, to: "New")
    #expect(openLibraryWithoutAModel().tag(withLastingID: lastingID)?.name == "New")
    try library.removeTag(#require(library.tags.first).id)
    #expect(library.tag(withLastingID: lastingID) == nil)
  }

  /// Guard what is asked before a Tag is removed.
  @Test func saysWhatRemovingATagTakesAway() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let entry = try await add(recording("memo"), to: library)
    let tag = try library.makeTag(named: "Work")
    #expect(library.removalText(of: tag.id) == "No recording is deleted.")
    try library.putTag(named: "Work", on: [entry.id])
    try library.setWords("א", of: tag.id)
    #expect(
      library.removalText(of: tag.id)
        == "It will be taken off 1 recording. No recording is deleted. Its word is deleted too.")
    try library.setWords("א\nב", of: tag.id)
    #expect(library.removalText(of: tag.id).hasSuffix("Its 2 words are deleted too."))
  }

  /// Guard what is on people's phones: a Library from before there was a list has the same Tags on
  /// the same Entries, which the list then keeps.
  @Test func makesTheListOfTagsFromTheEntries() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let entry = try await add(recording("memo"), to: library)
    try library.putTag(named: "Budget", on: [entry.id])
    try library.putTag(named: "תקציב", on: [entry.id])
    try FileManager.default.removeItem(at: tagsFile)

    let updated = openLibraryWithoutAModel()
    #expect(updated.entries[0].tags.map(\.name) == names(library))
    #expect(names(updated) == names(library))
    try updated.takeTag(#require(updated.tags.first).id, off: [entry.id])
    #expect(names(openLibraryWithoutAModel()) == names(library))
  }

  /// Guard a list that cannot be read: it is left as it is, no words can be kept, and the names on
  /// the Entries work as before.
  @Test(arguments: [#"{"formatVersion":99,"tags":[]}"#, "damaged"])
  func leavesAListOfTagsAloneThatCannotBeRead(_ contents: String) async throws {
    defer { removeRoot() }
    let first = openLibraryWithoutAModel()
    let entry = try await add(recording("memo"), to: first)
    try first.putTag(named: "Budget", on: [entry.id])
    try Data(contents.utf8).write(to: tagsFile)

    let library = openLibraryWithoutAModel()
    #expect(!library.canKeepWords)
    #expect(names(library) == ["Budget"])
    let budget = try #require(library.tags.first)
    #expect(throws: TagFailure.unreadableTags) { try library.setWords("א", of: budget.id) }
    #expect(throws: TagFailure.unreadableTags) { try library.makeTag(named: "New", words: "א") }
    try library.renameTag(budget.id, to: "Money")
    try library.putTag(named: "New", on: [entry.id])

    #expect(names(openLibraryWithoutAModel()) == ["Money", "New"])
    #expect(try String(contentsOf: tagsFile, encoding: .utf8) == contents)
  }

  // MARK: The words of a Transcription

  /// Guard the point of it all: a Recording that is added with Tags has them, and the words of all
  /// of them help. One without any is transcribed as it always was.
  @Test func helpsATranscriptionWithTheWordsOfAllItsTags() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let one = try library.makeTag(named: "One", words: "א\nב")
    let other = try library.makeTag(named: "Other", words: "ב\nג")
    _ = try library.makeTag(named: "Unused", words: "ד")

    _ = try await add(recording("plain", level: 0.1), to: library)
    let addition = await library.add(
      try recording("tagged", level: 0.2), options: TranscriptionOptions(),
      tags: [one.id, other.id])
    try await wait { !library.isUnderway }

    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      return
    }
    #expect(entry.tags == [one, other])
    #expect(recognizer.wordsOfStreams == [[], ["א", "ב", "ג"]])
    #expect(openLibraryWithoutAModel().entries.first?.tags == [one, other])
  }

  /// Guard a Tag that is renamed or removed while the file it was picked for is still being added.
  @Test func followsTagsThatChangeWhileAFileIsAdded() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let renamed = try library.makeTag(named: "Game", words: "א")
    let removed = try library.makeTag(named: "Old")
    let file = try recording("long", seconds: 60)
    let addition = Task {
      await library.add(
        file, options: TranscriptionOptions(), tags: [renamed.id, removed.id])
    }
    // It has begun by then.
    await Task.yield()
    try library.renameTag(renamed.id, to: "Campaign")
    try library.removeTag(removed.id)

    guard case .added(let entry) = await addition.value else {
      Issue.record("Expected a new Entry")
      return
    }
    #expect(entry.tags.map(\.name) == ["Campaign"])
    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(library) == ["Campaign"])
      #expect(words(of: "Campaign", in: library) == ["א"])
      #expect(library.entries.map { $0.tags.map(\.name) } == [["Campaign"]])
    }
  }

  /// Guard Tags that are picked while a Transcription waits, which count, and while it runs, which
  /// leave it alone. The Recording is not saved, and is saved with them.
  @Test func helpsAWaitingTranscriptionWithTheTagsPickedMeanwhile() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let tag = try library.makeTag(named: "Game", words: "ביהולדר")
    let running = try await share(recording("one", level: 0.1), to: unsaved).id
    for await _ in recognizer.firstBlockHeld { break }
    let waiting = try await share(recording("two", level: 0.2), to: unsaved).id

    try library.putTag(named: "Game", on: [running, waiting])
    #expect(library.spread(of: tag.id, over: [running, waiting]) == .all)
    // It is still waiting when it moves to the Library, and has its Tags there.
    #expect(try await save(waiting, of: unsaved).tags == [tag])
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway && unsaved.recordings.allSatisfy { !$0.isUnderway } }

    #expect(recognizer.wordsOfStreams == [[], ["ביהולדר"]])
    #expect(try recording(running, in: unsaved).tags == [tag])
    let reopened = openLibraryWithoutAModel()
    #expect(reopened.entries.map(\.tags) == [[tag]])
    #expect(openUnsaved(beside: reopened).recordings.map(\.tags) == [[tag]])
  }

  /// Guard Transcribe Again, which is how words get into a Transcript that is there, and that
  /// putting a Tag on the Recording does nothing by itself.
  @Test func transcribesAgainWithTheWordsOfToday() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let entry = try await add(recording("one", level: 0.1), to: library).id
    let shared = try await shareFinished("two", level: 0.2, to: unsaved).id
    try await wait { !library.isUnderway }
    let tag = try library.makeTag(named: "Game", words: "ביהולדר")

    try library.putTag(named: "Game", on: [entry, shared])
    #expect(!library.isUnderway)
    library.transcribe(entry, with: try #require(library.entries[0].shownModel))
    unsaved.transcribe(shared, with: try #require(unsaved.recordings[0].shownModel))
    try await wait {
      library.entries[0].anotherTranscriptCount == 1
        && unsaved.recordings[0].anotherTranscriptCount == 1
    }

    #expect(recognizer.wordsOfStreams == [[], [], ["ביהולדר"], ["ביהולדר"]])
    #expect(library.entries[0].tags == [tag])
    #expect(try await save(shared, of: unsaved).anotherTranscriptCount == 1)
  }

  // MARK: Recordings that are not saved

  /// Guard renaming and removing a Tag, which reach every Recording, saved or not.
  @Test func changesATagOnRecordingsThatAreNotSaved() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let id = try await shareFinished(to: unsaved).id
    try library.putTag(named: "Old", on: [id])
    let old = try #require(library.tags.first)
    #expect(library.removalText(of: old.id).contains("1 recording"))

    let new = try #require(try library.renameTag(old.id, to: "New"))
    #expect(unsaved.recordings[0].tags == [new])
    try library.removeTag(new.id)
    #expect(unsaved.recordings[0].tags == [])
    #expect(library.tags.isEmpty)
  }

  /// Guard adding the file of an Unsaved Recording: the Entry has the Tags of both.
  @Test func keepsTheTagsOfAnUnsavedRecordingWhoseFileIsAdded() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let shared = try await shareFinished(to: unsaved)
    try library.putTag(named: "One", on: [shared.id])
    let other = try library.makeTag(named: "Other")

    let addition = await library.add(
      try recording("again"), options: TranscriptionOptions(), tags: [other.id])

    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      return
    }
    #expect(entry.id == shared.id)
    #expect(entry.tags.map(\.name) == ["One", "Other"])
  }
}
