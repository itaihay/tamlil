import Foundation
import TamlilCore
import Testing

/// Specify what the Library tells of a file before it is added, for the person to decide
/// whether to.
extension LibraryTests {
  // MARK: Looking at a file

  /// Guard what is shown of a picked file, and that looking at it saves nothing.
  @Test func tellsTheLengthAndTheSizeOfAFileWithoutAddingIt() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let file = try recording("Team meeting", seconds: 2.5)
    let size = try Data(contentsOf: file).count

    let found = try await library.examine(file)

    #expect(found.length == 2.5)
    #expect(found.size == size)
    #expect(found.existing == nil)
    #expect(found.detailsText == "3\u{A0}sec\(detailSeparator)\(sizeText(size))")
    #expect(library.entries.isEmpty)
    let directory = root.appending(path: "Library").path
    #expect(!FileManager.default.fileExists(atPath: directory))
  }

  /// Guard a file saved before, which is told by its audio and leads to its Entry, and
  /// is described all the same.
  @Test func tellsWhichEntryAlreadyHoldsAFile() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let original = try recording("memo", level: 0.1, seconds: 1.5)
    let entry = try await add(original, to: library)
    let renamed = try rename(original, to: "renamed.wav")

    let found = try await library.examine(renamed)

    #expect(found.existing == entry)
    #expect(found.length == 1.5)
    #expect(library.entries == [entry])
  }

  /// Guard against choosing options for nothing: a file that is not audio is refused
  /// before them, for the reason that adding it would give.
  @Test func refusesAFileThatIsNotAudioBeforeItIsAdded() async throws {
    defer { removeRoot() }
    let written = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data("not audio".utf8).write(to: written)
    let file = try rename(written, to: "notes.m4a")
    let library = openLibraryWithoutAModel()

    await #expect(throws: AdditionFailure.unreadableRecording) { try await library.examine(file) }
    #expect(await library.add(file) == .failed(.unreadableRecording))
  }

  /// Guard a file that went away since it was picked, as one in iCloud can.
  @Test func refusesAFileThatIsGone() async throws {
    defer { removeRoot() }
    let file = try recording("memo")
    try FileManager.default.removeItem(at: file)
    let library = openLibraryWithoutAModel()

    await #expect(throws: AdditionFailure.notSaved) { try await library.examine(file) }
    #expect(await library.add(file) == .failed(.notSaved))
  }

  // MARK: The wait

  /// Guard how long a new file will have to wait: for the running Entry and every waiting
  /// one, wherever they are, and for none that has ended.
  @Test func countsTheEntriesAheadOfANewOne() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    #expect(library.aheadCount == 0)

    _ = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let folder = try library.makeFolder(named: "Work", in: nil)
    _ = await library.add(
      try recording("two", level: 0.2), to: folder, options: TranscriptionOptions())
    let third = try await add(recording("three", level: 0.3), to: library)
    #expect(library.aheadCount == 3)

    library.cancel(third.id)
    #expect(library.aheadCount == 2)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(library.aheadCount == 0)
  }

  /// Guard against forgetting what is in the same Line for somebody else: a Transcription
  /// that a shortcut asked for, or one of an Unsaved Recording.
  @Test func countsWhatIsAheadOfANewOneWithoutBeingAnEntry() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = Line(scheduler: scheduler) { Transcriber(recognizer: recognizer) }
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"), line: line)
    let running = line.transcribe(
      try recording("shortcut", level: 0.1), .next, for: .shortcut)
    for await _ in recognizer.firstBlockHeld { break }
    #expect(library.aheadCount == 1)

    _ = try await add(recording("one", level: 0.2), to: library)
    let waiting = line.transcribe(try recording("shared", level: 0.3), .next, for: .screen)
    #expect(library.aheadCount == 3)

    waiting.cancel()
    #expect(library.aheadCount == 2)
    running.cancel()
    #expect(library.aheadCount == 1)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(library.aheadCount == 0)
  }

  /// Guard the Entries that were left waiting because the speech model could not be loaded.
  @Test func countsTheEntriesThatNoLineHas() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    _ = try await add(recording("one", level: 0.1), to: library)
    _ = try await add(recording("two", level: 0.2), to: library)

    #expect(library.aheadCount == 2)
  }
}
