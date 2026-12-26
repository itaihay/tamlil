import Foundation
import TamlilCore
import Testing

/// Specify how the Library is sorted into Folders.
///
/// They are part of `LibraryTests` so as to run one after another with the rest,
/// and share what those tests are made with.
extension Library {
  /// Delete the Folder `id` alone, as a person does who keeps what is in it.
  func deleteFolderKeepingContents(_ id: Folder.ID) throws(FolderFailure) {
    try delete(entries: [], folders: [id], keepingContents: true)
  }

  /// Delete the Folder `id` with every Folder and Entry inside it.
  func deleteFolderWithContents(_ id: Folder.ID) throws(FolderFailure) {
    try delete(entries: [], folders: [id], keepingContents: false)
  }
}

extension LibraryTests {
  /// Add a Recording to `place` and return its new Entry.
  func add(
    _ recording: URL, to library: Library<FakeRecognizer>, in place: Folder.ID?
  ) async throws -> Entry {
    let addition = await library.add(recording, to: place, options: TranscriptionOptions())
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    return entry
  }

  func names(in place: Folder.ID?, of library: Library<FakeRecognizer>) -> [String] {
    library.folders(in: place).map(\.name) + library.entries(in: place).map(\.name)
  }

  private var foldersFile: URL { root.appending(path: "Library/Folders.json") }

  /// Run `body` while nothing can be written to the Library, because a file
  /// stands where its directory should be.
  private func withNothingWritable(_ body: () throws -> Void) throws {
    let directory = root.appending(path: "Library")
    let aside = root.appending(path: "Aside")
    try FileManager.default.moveItem(at: directory, to: aside)
    try Data().write(to: directory)
    try body()
    try FileManager.default.removeItem(at: directory)
    try FileManager.default.moveItem(at: aside, to: directory)
  }

  // MARK: Making Folders

  /// Guard sorting itself: every place shows what is directly in it, Folders by
  /// name and Entries newest first, also after a restart.
  @Test func listsWhatIsInEachPlaceInOrder() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    try library.makeFolder(named: "Year 10", in: work)
    try library.makeFolder(named: "Year 9", in: work)
    try library.makeFolder(named: "archive", in: nil)
    _ = try await add(recording("one", level: 0.1), to: library, in: nil)
    _ = try await add(recording("two", level: 0.2), to: library, in: work)
    _ = try await add(recording("three", level: 0.3), to: library, in: nil)
    _ = try await add(recording("four", level: 0.4), to: library, in: work)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["archive", "Work", "three", "one"])
      #expect(names(in: work, of: library) == ["Year 9", "Year 10", "four", "two"])
      #expect(library.entries.map(\.name) == ["four", "three", "two", "one"])
    }
  }

  /// Guard when a new person is welcomed: only while there is nothing at all, so not
  /// with an empty Folder, nor when every Recording is inside one.
  @Test func isEmptyOnlyWithoutEntriesAndFolders() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    #expect(library.isEmpty)

    let work = try library.makeFolder(named: "Work", in: nil)
    #expect(!library.isEmpty)

    let entry = try await add(recording("one"), to: library, in: work)
    try library.deleteFolderKeepingContents(work)
    #expect(!library.isEmpty)
    #expect(!openLibraryWithoutAModel().isEmpty)

    try library.delete(entry.id)
    #expect(library.isEmpty)
  }

  /// Guard the order of Hebrew names among themselves.
  @Test func listsFoldersWithHebrewNamesByName() throws {
    defer { removeRoot() }
    let library = openLibrary()
    for name in ["שיעורים", "בית", "עבודה"] { try library.makeFolder(named: name, in: nil) }

    #expect(names(in: nil, of: library) == ["בית", "עבודה", "שיעורים"])
  }

  /// Guard the names that a new Folder may have: none of those in its place,
  /// however they are written, but any of those elsewhere.
  @Test func refusesANewFolderWithABlankOrTakenName() throws {
    defer { removeRoot() }
    let library = openLibrary()
    let work = try library.makeFolder(named: " \n Work \n", in: nil)
    #expect(library.folder(work)?.name == "Work")

    #expect(throws: FolderFailure.blankName) { try library.makeFolder(named: " \n ", in: nil) }
    #expect(throws: FolderFailure.namesTaken(["Work"])) {
      try library.makeFolder(named: "wORK ", in: nil)
    }
    #expect(names(in: nil, of: library) == ["Work"])

    try library.makeFolder(named: "Work", in: work)
    #expect(names(in: work, of: library) == ["Work"])
  }

  // MARK: Renaming Folders

  /// Guard a new name: it holds after a restart, and may differ from the old one
  /// in case alone.
  @Test func renamesAFolder() throws {
    defer { removeRoot() }
    let library = openLibrary()
    let folder = try library.makeFolder(named: "work", in: nil)

    try library.renameFolder(folder, to: "Work")
    #expect(names(in: nil, of: library) == ["Work"])
    try library.renameFolder(folder, to: "\n Lectures ")
    #expect(names(in: nil, of: library) == ["Lectures"])
    #expect(names(in: nil, of: openLibrary()) == ["Lectures"])
  }

  /// Guard the old name against one that cannot be had.
  @Test func keepsTheNameOfAFolderWhenTheNewOneIsBlankOrTaken() throws {
    defer { removeRoot() }
    let library = openLibrary()
    let folder = try library.makeFolder(named: "Lectures", in: nil)
    try library.makeFolder(named: "Work", in: nil)

    #expect(throws: FolderFailure.blankName) { try library.renameFolder(folder, to: " ") }
    #expect(throws: FolderFailure.namesTaken(["Work"])) {
      try library.renameFolder(folder, to: "WORK")
    }
    #expect(names(in: nil, of: library) == ["Lectures", "Work"])
  }

  // MARK: Moving

  /// Guard several things moved at once, a Folder with everything in it, there
  /// and back.
  @Test func movesEntriesAndFoldersTogether() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let year = try library.makeFolder(named: "2026", in: nil)
    let inner = try library.makeFolder(named: "May", in: year)
    let deep = try await add(recording("deep", level: 0.1), to: library, in: inner)
    let one = try await add(recording("one", level: 0.2), to: library, in: nil)
    let two = try await add(recording("two", level: 0.3), to: library, in: nil)

    try library.move(entries: [one.id, two.id], folders: [year], to: work)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["Work"])
      #expect(names(in: work, of: library) == ["2026", "two", "one"])
      #expect(names(in: inner, of: library) == ["deep"])
      #expect(library.path(to: deep.id) == [work, year, inner])
      #expect(library.path(to: one.id) == [work])
    }

    try library.move(entries: [one.id], folders: [year], to: nil)
    #expect(names(in: nil, of: library) == ["2026", "Work", "one"])
    #expect(library.path(to: one.id).isEmpty)
    #expect(library.path(to: deep.id) == [year, inner])
  }

  /// Guard against losing a Folder inside itself.
  @Test func refusesToMoveAFolderIntoItself() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let outer = try library.makeFolder(named: "Outer", in: nil)
    let middle = try library.makeFolder(named: "Middle", in: outer)
    let inner = try library.makeFolder(named: "Inner", in: middle)
    let entry = try await add(recording("memo"), to: library, in: nil)

    for place in [outer, middle, inner] {
      #expect(throws: FolderFailure.insideItself) {
        try library.move(entries: [entry.id], folders: [outer], to: place)
      }
    }
    #expect(names(in: nil, of: library) == ["Outer", "memo"])
  }

  /// Guard against mixing two Folders of one name: nothing of what was chosen
  /// moves, not even what could.
  @Test func movesNothingWhenOneOfTheNamesIsTaken() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    try library.makeFolder(named: "Notes", in: work)
    let notes = try library.makeFolder(named: "notes", in: nil)
    let other = try library.makeFolder(named: "Other", in: nil)
    let entry = try await add(recording("memo"), to: library, in: nil)

    #expect(throws: FolderFailure.namesTaken(["Notes"])) {
      try library.move(entries: [entry.id], folders: [notes, other], to: work)
    }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["notes", "Other", "Work", "memo"])
      #expect(names(in: work, of: library) == ["Notes"])
    }
  }

  /// Guard two Folders of one name that come from different places, neither of
  /// which is where they are going.
  @Test func refusesToMoveTwoFoldersOfOneNameToOnePlace() throws {
    defer { removeRoot() }
    let library = openLibrary()
    let work = try library.makeFolder(named: "Work", in: nil)
    let home = try library.makeFolder(named: "Home", in: nil)
    let one = try library.makeFolder(named: "2026", in: work)
    let other = try library.makeFolder(named: "2026", in: home)

    #expect(throws: FolderFailure.namesTaken(["2026"])) {
      try library.move(entries: [], folders: [one, other], to: nil)
    }
    #expect(names(in: work, of: library) == ["2026"])
    #expect(names(in: home, of: library) == ["2026"])
  }

  /// Guard something moved to where it is already, which its own name must not
  /// prevent.
  @Test func leavesWhatIsAlreadyInThePlaceItIsMovedTo() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let entry = try await add(recording("memo"), to: library, in: nil)

    try library.move(entries: [entry.id], folders: [work], to: nil)

    #expect(names(in: nil, of: library) == ["Work", "memo"])
  }

  /// Guard the running Transcription and the Line against a move, and the move
  /// against what they write when they end.
  @Test func movesEntriesWithoutDisturbingTheirTranscriptions() async throws {
    defer { removeRoot() }
    let live = LiveText(segments: [segments[0]])
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [live], holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)
    let work = try library.makeFolder(named: "Work", in: nil)
    let first = try await add(recording("one", level: 0.1, seconds: 2), to: library, in: nil)
    let second = try await add(recording("two", level: 0.2), to: library, in: nil)
    let third = try await add(recording("three", level: 0.3), to: library, in: nil)
    try await wait { library.entries.last?.liveText == live }

    try library.move(entries: [first.id, third.id], folders: [], to: work)

    #expect(library.entries(in: work).map(\.state) == [.waiting, .transcribing])
    #expect(library.entries(in: work).last?.liveText == live)
    recognizer.letSecondBlockThrough()
    try await wait { !library.isUnderway }

    #expect(levelsHeard(by: recognizer) == [0.1, 0.1, 0.2, 0.3])
    #expect(recognizer.requests.count { $0 == .start } == 3)
    #expect(library.entries.allSatisfy { $0.state == .finished })
    #expect(library.transcript(of: first.id) == Transcript(segments: segments))
    #expect(openLibraryWithoutAModel().entries(in: work).map(\.id) == [third.id, first.id])
    #expect(library.entries(in: nil).map(\.id) == [second.id])
  }

  /// Guard a move that fails partway: each Entry is shown where it really is.
  @Test func showsWhatWasMovedWhenAMoveFailsPartway() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let home = try library.makeFolder(named: "Home", in: nil)
    let stuck = try await add(recording("stuck", level: 0.1), to: library, in: nil)
    let moved = try await add(recording("moved", level: 0.2), to: library, in: nil)

    try withoutFiles(of: stuck) {
      #expect(throws: FolderFailure.notWritten) {
        try library.move(entries: [stuck.id, moved.id], folders: [home], to: work)
      }
    }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["Work", "stuck"])
      #expect(names(in: work, of: library) == ["Home", "moved"])
    }
  }

  // MARK: What a Folder shows

  /// Guard the marks: they follow the Entries at every depth above them, and one
  /// that the person cancelled is no problem.
  @Test func marksEveryFolderAnEntryIsInside() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, failingFirstStream: true)
    let closed = openLibraryWithoutAModel()
    let outer = try closed.makeFolder(named: "Outer", in: nil)
    let inner = try closed.makeFolder(named: "Inner", in: outer)
    let other = try closed.makeFolder(named: "Other", in: nil)
    let failing = try await add(recording("failing", level: 0.1), to: closed, in: inner)
    _ = try await add(recording("fine", level: 0.2), to: closed, in: outer)
    let cancelled = try await add(recording("cancelled", level: 0.3), to: closed, in: other)
    #expect(closed.folders(in: nil).map(\.entryCount) == [1, 2])
    #expect(closed.folders(in: nil).map(\.isUnderway) == [true, true])

    closed.cancel(cancelled.id)
    #expect(closed.folders(in: nil).map(\.isUnderway) == [false, true])
    #expect(closed.folders(in: nil).map(\.hasProblem) == [false, false])

    let library = openLibrary(hearing: recognizer)
    try await wait { !library.isUnderway }
    #expect(library.folder(outer)?.hasProblem == true)
    #expect(library.folder(inner)?.hasProblem == true)
    #expect(library.folder(other)?.hasProblem == false)
    #expect(library.folders(in: nil).map(\.isUnderway) == [false, false])

    library.tryAgain(failing.id)
    #expect(library.folder(outer)?.isUnderway == true)
    #expect(library.folder(outer)?.hasProblem == false)
    try await wait { !library.isUnderway }
    #expect(library.folder(outer)?.hasProblem == false)
    #expect(library.folder(outer)?.entryCount == 2)
    #expect(library.folder(outer)?.countText == "2")
    #expect(library.folder(inner)?.entryCount == 1)
  }

  /// Guard the mark of an Entry that was running when the app was closed.
  @Test func marksAFolderWithAnInterruptedEntry() async throws {
    defer { removeRoot() }
    let held = FakeRecognizer(holdingFirstBlock: true)
    let closed = openLibrary(hearing: held)
    let work = try closed.makeFolder(named: "Work", in: nil)
    _ = try await add(recording("memo"), to: closed, in: work)
    for await _ in held.firstBlockHeld { break }
    #expect(closed.folder(work)?.isUnderway == true)

    let library = openLibraryWithoutAModel()

    #expect(library.folder(work)?.hasProblem == true)
    #expect(library.folder(work)?.isUnderway == false)
    held.letFirstBlockThrough()
    try await wait { !closed.isUnderway }
  }

  /// Guard the words of a Folder, which count at every depth. One that is running is
  /// told apart from those that wait for it.
  @Test func saysWhatStandsInsideAFolder() async throws {
    defer { removeRoot() }
    let held = FakeRecognizer(holdingFirstBlock: true)
    let closed = openLibrary(hearing: held)
    let outer = try closed.makeFolder(named: "Outer", in: nil)
    let inner = try closed.makeFolder(named: "Inner", in: outer)
    #expect(closed.folder(outer)?.recordingCountText == "0 recordings")
    #expect(closed.folder(outer)?.runningText == nil)
    #expect(closed.folder(outer)?.waitingText == nil)
    #expect(closed.folder(outer)?.attentionText == nil)

    _ = try await add(recording("one", level: 0.1), to: closed, in: inner)
    for await _ in held.firstBlockHeld { break }
    #expect(closed.folder(outer)?.recordingCountText == "1 recording")
    #expect(closed.folder(outer)?.runningText == "1 running")
    #expect(closed.folder(outer)?.waitingText == nil)
    _ = try await add(recording("two", level: 0.2), to: closed, in: inner)
    _ = try await add(recording("three", level: 0.3), to: closed, in: outer)
    #expect(closed.folder(outer)?.recordingCountText == "3 recordings")
    #expect(closed.folder(outer)?.runningText == "1 running")
    #expect(closed.folder(outer)?.waitingText == "2 waiting")
    #expect(closed.folder(inner)?.waitingText == "1 waiting")
    #expect(closed.folder(outer)?.attentionText == nil)

    // The one that was running is interrupted by the restart.
    let library = openLibraryWithoutAModel()
    #expect(library.folder(outer)?.runningText == nil)
    #expect(library.folder(outer)?.waitingText == "2 waiting")
    #expect(library.folder(outer)?.attentionText == "Needs attention")
    held.letFirstBlockThrough()
    try await wait { !closed.isUnderway }
  }

  // MARK: Adding to a Folder

  /// Guard a file that is in the Library already: it is found in its Folder, and
  /// not brought to the one that is open.
  @Test func leavesAnEntryInItsFolderWhenItsFileIsAddedElsewhere() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let home = try library.makeFolder(named: "Home", in: nil)
    let file = try recording("memo")
    let entry = try await add(file, to: library, in: work)

    #expect(
      await library.add(file, to: home, options: TranscriptionOptions())
        == .alreadySaved(entry))
    #expect(library.path(to: entry.id) == [work])
  }

  /// Guard a shared Recording: it is saved to the main page.
  @Test func savesATranscribedRecordingOnTheMainPage() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    try library.makeFolder(named: "Work", in: nil)

    _ = await library.save(
      try recording("shared"), with: Transcript(segments: segments),
      options: TranscriptionOptions())

    #expect(library.entries(in: nil).map(\.name) == ["shared"])
  }

  /// Guard a Recording whose Folder goes while it is on its way there.
  @Test func addsToTheMainPageWhenTheFolderIsDeletedMeanwhile() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let outer = try library.makeFolder(named: "Outer", in: nil)
    let inner = try library.makeFolder(named: "Inner", in: outer)
    let file = try recording("memo")
    // Begun first, since both take their turns on the main actor.
    let addition = Task {
      await library.add(file, to: inner, options: TranscriptionOptions())
    }
    let deletion = Task { try library.deleteFolderWithContents(inner) }
    try await deletion.value
    #expect(library.entries.isEmpty)
    _ = await addition.value

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["Outer", "memo"])
    }
  }

  // MARK: Deleting Folders

  /// Guard an empty Folder, which either way of deleting takes away.
  @Test func deletesAnEmptyFolder() throws {
    defer { removeRoot() }
    let library = openLibrary()
    let one = try library.makeFolder(named: "One", in: nil)
    let two = try library.makeFolder(named: "Two", in: nil)
    #expect(library.folders(in: nil).map(\.isEmpty) == [true, true])
    #expect(library.folders(in: nil).map(\.countText) == ["Empty", "Empty"])

    try library.deleteFolderKeepingContents(one)
    try library.deleteFolderWithContents(two)

    #expect(library.folders(in: nil).isEmpty)
    #expect(openLibrary().folders(in: nil).isEmpty)
  }

  /// Guard keeping what is in a Folder: it moves up one level, and what is
  /// deeper stays where it is. An inner Folder may have the name of the one that
  /// goes.
  @Test func movesTheContentsOfADeletedFolderUpOneLevel() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let outer = try library.makeFolder(named: "Outer", in: nil)
    let year = try library.makeFolder(named: "2026", in: outer)
    let inner = try library.makeFolder(named: "2026", in: year)
    let entry = try await add(recording("memo", level: 0.1), to: library, in: year)
    let deep = try await add(recording("deep", level: 0.2), to: library, in: inner)
    #expect(library.folder(year)?.isEmpty == false)

    try library.deleteFolderKeepingContents(year)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["Outer"])
      #expect(library.folders(in: outer).map(\.id) == [inner])
      #expect(library.entries(in: outer).map(\.id) == [entry.id])
      #expect(library.entries(in: inner).map(\.id) == [deep.id])
      #expect(library.entries.map(\.state) == [.waiting, .waiting])
    }
  }

  /// Guard against mixing two Folders of one name by deleting the one around
  /// them: nothing changes, and the answer says which.
  @Test func keepsAFolderWhoseInnerFoldersHaveNamesTakenAbove() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    for name in ["may", "June", "July"] { try library.makeFolder(named: name, in: work) }
    for name in ["May", "June"] { try library.makeFolder(named: name, in: nil) }
    _ = try await add(recording("memo"), to: library, in: work)

    #expect(throws: FolderFailure.namesTaken(["June", "May"])) {
      try library.deleteFolderKeepingContents(work)
    }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["June", "May", "Work"])
      #expect(names(in: work, of: library) == ["July", "June", "may", "memo"])
    }
  }

  /// Guard deleting everything in a Folder: nothing of it is left, its running
  /// Transcription stops, and the Line goes on with what is elsewhere.
  @Test func deletesAFolderWithEverythingInside() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let outer = try library.makeFolder(named: "Outer", in: nil)
    let inner = try library.makeFolder(named: "Inner", in: outer)
    _ = try await add(recording("running", level: 0.1), to: library, in: inner)
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await add(recording("waiting", level: 0.2), to: library, in: outer)
    let other = try await add(recording("other", level: 0.3), to: library, in: nil)

    try library.deleteFolderWithContents(outer)

    #expect(library.folders(in: nil).isEmpty)
    #expect(library.entries.map(\.id) == [other.id])
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(levelsHeard(by: recognizer) == [0.1, 0.3])
    #expect(state(of: other, in: library) == .finished)
    #expect(openLibraryWithoutAModel().entries == library.entries)
    // The Folders, and the details, audio and Transcript of the other Entry.
    #expect(try filesKept().count == 4)
  }

  /// Guard a deletion that is cut short: the Folder is still there with what is
  /// left, also after a restart, and can be deleted again.
  @Test func keepsAFolderUntilAllThatIsInItIsDeleted() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let stuck = try await add(recording("stuck", level: 0.1), to: library, in: work)
    _ = try await add(recording("gone", level: 0.2), to: library, in: work)

    try withoutFiles(of: stuck) {
      #expect(throws: FolderFailure.notWritten) { try library.deleteFolderWithContents(work) }
    }
    #expect(names(in: work, of: library) == ["stuck"])
    #expect(library.folder(work)?.entryCount == 1)

    let reopened = openLibraryWithoutAModel()
    #expect(names(in: work, of: reopened) == ["stuck"])
    try reopened.deleteFolderWithContents(work)
    #expect(names(in: nil, of: reopened).isEmpty)
  }

  /// Guard the other deletion that is cut short in the same way.
  @Test func keepsAFolderUntilAllThatIsInItIsMovedUp() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let stuck = try await add(recording("stuck", level: 0.1), to: library, in: work)
    _ = try await add(recording("moved", level: 0.2), to: library, in: work)

    try withoutFiles(of: stuck) {
      #expect(throws: FolderFailure.notWritten) { try library.deleteFolderKeepingContents(work) }
    }
    #expect(names(in: nil, of: library) == ["Work", "moved"])
    #expect(names(in: work, of: library) == ["stuck"])

    try library.deleteFolderKeepingContents(work)
    #expect(names(in: nil, of: library) == ["moved", "stuck"])
  }

  // MARK: Searching in Folders

  /// Guard the reach of a search: a Folder with its inner Folders, or everything
  /// from the main page, and never the names of Folders.
  @Test func searchesOnlyWhatIsInsideTheFolder() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let work = try library.makeFolder(named: "Work", in: nil)
    let inner = try library.makeFolder(named: "Calls", in: work)
    for name in ["main", "outer", "inner"] {
      try await save(name, saying: "שלום", in: library)
    }
    let ids = Dictionary(uniqueKeysWithValues: library.entries.map { ($0.name, $0.id) })
    try library.move(entries: [try #require(ids["outer"])], folders: [], to: work)
    try library.move(entries: [try #require(ids["inner"])], folders: [], to: inner)

    #expect(
      try await search(library, for: "שלום", in: work).map(\.entry.name) == ["inner", "outer"])
    #expect(try await search(library, for: "שלום", in: inner).map(\.entry.name) == ["inner"])
    #expect(try await search(library, for: "שלום").map(\.entry.name) == ["inner", "outer", "main"])
    #expect(try await search(library, for: "outer", in: inner).isEmpty)
    #expect(try await search(library, for: "Calls").isEmpty)
  }

  /// Guard telling results apart: each names its Folder, unless all are in one
  /// place, and follows a move during the search.
  @Test func namesTheFoldersOfWhatItFindsInSeveral() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let work = try library.makeFolder(named: "Work", in: nil)
    try await save("one", saying: "שלום", in: library)
    try await save("two", saying: "שלום", in: library)
    #expect(try await search(library, for: "שלום").map(\.folderName) == [nil, nil])
    let ids = library.entries.map(\.id)

    try library.move(entries: [ids[0]], folders: [], to: work)
    #expect(library.searchResults?.entries.map(\.folderName) == ["Work", nil])
    try library.move(entries: [ids[1]], folders: [], to: work)
    #expect(library.searchResults?.entries.map(\.folderName) == [nil, nil])

    #expect(try await search(library, for: "שלום", in: work).count == 2)
    try library.move(entries: [ids[0]], folders: [], to: nil)
    #expect(library.searchResults?.entries.map(\.entry.name) == ["one"])
    try library.move(entries: [ids[0]], folders: [], to: work)
    try await wait { library.searchResults?.entries.map(\.spoken?.count) == [1, 1] }
  }

  // MARK: Folders and the disk

  /// Guard against showing a change that did not happen: none of them can be
  /// written, and everything is as it was.
  @Test func changesNothingThatCannotBeWritten() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let home = try library.makeFolder(named: "Home", in: nil)
    let entry = try await add(recording("memo"), to: library, in: work)

    try withNothingWritable {
      #expect(throws: FolderFailure.notWritten) { try library.makeFolder(named: "New", in: nil) }
      #expect(throws: FolderFailure.notWritten) { try library.renameFolder(work, to: "New") }
      #expect(throws: FolderFailure.notWritten) {
        try library.move(entries: [], folders: [home], to: work)
      }
      #expect(throws: FolderFailure.notWritten) {
        try library.move(entries: [entry.id], folders: [], to: home)
      }
      #expect(throws: FolderFailure.notWritten) { try library.deleteFolderKeepingContents(home) }
      #expect(throws: FolderFailure.notWritten) { try library.deleteFolderWithContents(work) }
    }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["Home", "Work"])
      #expect(names(in: work, of: library) == ["memo"])
    }
  }

  /// Guard what is already on people's phones: an Entry from before there were
  /// Folders is on the main page, and can be sorted.
  @Test func sortsAnEntrySavedBeforeThereWereFolders() throws {
    defer { removeRoot() }
    let id = try saveEntryOfTheFirstVersion()
    let library = openLibraryWithoutAModel()
    #expect(library.entries(in: nil).map(\.id) == [id])

    let work = try library.makeFolder(named: "Work", in: nil)
    try library.move(entries: [id], folders: [], to: work)

    #expect(openLibraryWithoutAModel().entries(in: work).map(\.name) == ["AUD-0001"])
  }

  /// Guard every Recording against the loss of the Folders: it is on the main
  /// page, and sorting can begin again.
  @Test func showsEveryEntryOnTheMainPageWhenTheFoldersAreMissing() async throws {
    defer { removeRoot() }
    let closed = openLibraryWithoutAModel()
    let work = try closed.makeFolder(named: "Work", in: nil)
    _ = try await add(recording("memo"), to: closed, in: work)
    try FileManager.default.removeItem(at: foldersFile)

    let library = openLibraryWithoutAModel()

    #expect(names(in: nil, of: library) == ["memo"])
    try library.makeFolder(named: "Work", in: nil)
    #expect(names(in: nil, of: library) == ["Work", "memo"])
  }

  /// Guard Folders that this version cannot read, because they are damaged, from
  /// a later version, or inside each other: nothing is changed or overwritten,
  /// every Entry is within reach, and all is back once they can be read again.
  @Test(arguments: [
    "not JSON",
    #"{"formatVersion":2,"folders":[]}"#,
    #"""
    {"formatVersion":1,"folders":[
      {"id":"00000000-0000-0000-0000-000000000001","name":"A",
       "parent":"00000000-0000-0000-0000-000000000002"},
      {"id":"00000000-0000-0000-0000-000000000002","name":"B",
       "parent":"00000000-0000-0000-0000-000000000001"}]}
    """#,
  ])
  func leavesFoldersItCannotReadAsTheyAre(contents: String) async throws {
    defer { removeRoot() }
    let closed = openLibraryWithoutAModel()
    let work = try closed.makeFolder(named: "Work", in: nil)
    let entry = try await add(recording("memo", level: 0.1), to: closed, in: work)
    let readable = try Data(contentsOf: foldersFile)
    try Data(contents.utf8).write(to: foldersFile)

    let library = openLibraryWithoutAModel()
    #expect(names(in: nil, of: library) == ["memo"])
    #expect(throws: FolderFailure.unreadableFolders) {
      try library.makeFolder(named: "New", in: nil)
    }
    #expect(throws: FolderFailure.unreadableFolders) {
      try library.move(entries: [entry.id], folders: [], to: nil)
    }
    #expect(library.rename(entry.id, to: "Renamed"))
    _ = try await add(recording("new", level: 0.2), to: library, in: work)
    #expect(names(in: nil, of: library) == ["new", "Renamed"])
    #expect(try Data(contentsOf: foldersFile) == Data(contents.utf8))

    try readable.write(to: foldersFile)
    #expect(names(in: work, of: openLibraryWithoutAModel()) == ["Renamed"])
  }

  /// Guard an inner Folder whose outer one is missing from the list: it is on
  /// the main page with what is in it.
  @Test func showsAFolderOnTheMainPageWhenTheOneAroundItIsMissing() throws {
    defer { removeRoot() }
    let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
    try FileManager.default.createDirectory(
      at: foldersFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    let contents = """
      {"formatVersion":1,"folders":[{"id":"\(id.uuidString)","name":"A",\
      "parent":"00000000-0000-0000-0000-000000000002"}]}
      """
    try Data(contents.utf8).write(to: foldersFile)

    #expect(openLibrary().folders(in: nil).map(\.id) == [id])
  }
}
