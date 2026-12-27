import Foundation
import Testing

import TamlilCore

/// Specify deleting several things of the Library at once.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift`
/// gives.
extension LibraryTests {
  // MARK: Deleting several at once

  /// Guard the queue when several Entries go at once: the running one stops, those
  /// waiting among them never start, and the next one that is left does.
  @Test func deletesSeveralEntriesAndMovesOn() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let running = try await add(recording("running", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let waiting = try await add(recording("waiting", level: 0.2), to: library)
    let other = try await add(recording("other", level: 0.3), to: library)

    try library.delete(entries: [running.id, waiting.id], folders: [], keepingContents: false)

    #expect(library.entries.map(\.id) == [other.id])
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(levelsHeard(by: recognizer) == [0.1, 0.3])
    #expect(state(of: other, in: library) == .finished)
    #expect(openLibraryWithoutAModel().entries == library.entries)
    // The details, audio and Transcript of the other Entry.
    #expect(try filesKept().count == 3)
  }

  /// Guard deleting Folders with all that is in them beside Entries: nothing of
  /// either is left, and what was not chosen stays.
  @Test func deletesFoldersWithTheirContentsBesideEntries() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let inner = try library.makeFolder(named: "Inner", in: work)
    let empty = try library.makeFolder(named: "Empty", in: nil)
    try library.makeFolder(named: "Personal", in: nil)
    _ = try await add(recording("deep", level: 0.1), to: library, in: inner)
    let loose = try await add(recording("loose", level: 0.2), to: library, in: nil)
    _ = try await add(recording("left", level: 0.3), to: library, in: nil)

    try library.delete(entries: [loose.id], folders: [work, empty], keepingContents: false)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["Personal", "left"])
      #expect(library.entries.map(\.name) == ["left"])
    }
  }

  /// Guard keeping what is in several Folders: it moves up one level, and only the
  /// Entries that were chosen themselves are deleted.
  @Test func keepsWhatIsInsideSeveralFolders() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let home = try library.makeFolder(named: "Home", in: nil)
    let one = try library.makeFolder(named: "One", in: home)
    let two = try library.makeFolder(named: "Two", in: home)
    // It may have the name of a Folder that goes at the same time.
    let inner = try library.makeFolder(named: "Two", in: one)
    _ = try await add(recording("a", level: 0.1), to: library, in: one)
    _ = try await add(recording("b", level: 0.2), to: library, in: two)
    _ = try await add(recording("deep", level: 0.3), to: library, in: inner)
    let loose = try await add(recording("loose", level: 0.4), to: library, in: home)

    try library.delete(entries: [loose.id], folders: [one, two], keepingContents: true)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: home, of: library) == ["Two", "b", "a"])
      #expect(library.folders(in: home).map(\.id) == [inner])
      #expect(names(in: inner, of: library) == ["deep"])
      #expect(library.entries.map(\.name) == ["deep", "b", "a"])
    }
  }

  /// Guard a Folder chosen together with the one around it: what is in it goes up
  /// to the first place that is left.
  @Test func movesWhatIsKeptPastEveryFolderThatGoes() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let home = try library.makeFolder(named: "Home", in: nil)
    let outer = try library.makeFolder(named: "Outer", in: home)
    let inner = try library.makeFolder(named: "Inner", in: outer)
    try library.makeFolder(named: "Innermost", in: inner)
    _ = try await add(recording("memo"), to: library, in: inner)

    try library.delete(entries: [], folders: [outer, inner], keepingContents: true)

    #expect(names(in: home, of: library) == ["Innermost", "memo"])
  }

  /// Guard against losing Entries to a refusal: when what is kept cannot go where it
  /// would have to, nothing at all is deleted, and the answer says why.
  @Test func deletesNothingWhenWhatIsKeptHasATakenName() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let one = try library.makeFolder(named: "One", in: nil)
    let two = try library.makeFolder(named: "Two", in: nil)
    try library.makeFolder(named: "May", in: one)
    try library.makeFolder(named: "may", in: two)
    let loose = try await add(recording("loose"), to: library, in: nil)

    do {
      try library.delete(entries: [loose.id], folders: [one, two], keepingContents: true)
      Issue.record("Expected a refusal")
    } catch {
      guard case .namesTaken(let names) = error else {
        Issue.record("Expected a taken name, got \(error)")
        return
      }
      // Either of the two may be the one that is in the way.
      #expect(names.map { $0.lowercased() } == ["may"])
    }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["One", "Two", "loose"])
      #expect(library.folders(in: one).count == 1)
      #expect(library.folders(in: two).count == 1)
    }
  }

  /// Guard against a refusal without a reason: Folders that end up in different
  /// places may have one name.
  @Test func keepsFoldersOfOneNameInDifferentPlaces() throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let home = try library.makeFolder(named: "Home", in: nil)
    let one = try library.makeFolder(named: "One", in: nil)
    let two = try library.makeFolder(named: "Two", in: home)
    try library.makeFolder(named: "May", in: one)
    try library.makeFolder(named: "May", in: two)

    try library.delete(entries: [], folders: [one, two], keepingContents: true)

    #expect(names(in: nil, of: library) == ["Home", "May"])
    #expect(names(in: home, of: library) == ["May"])
  }

  /// Guard a deletion that is cut short: the Folders are still there with what is
  /// left, also after a restart, and doing the same again finishes it.
  @Test(arguments: [true, false])
  func keepsTheFoldersUntilAllThatWasChosenIsDeleted(keepingContents: Bool) async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    _ = try await add(recording("inside", level: 0.1), to: library, in: work)
    let stuck = try await add(recording("stuck", level: 0.2), to: library, in: nil)
    let gone = try await add(recording("gone", level: 0.3), to: library, in: nil)

    try withoutFiles(of: stuck) {
      #expect(throws: FolderFailure.notWritten) {
        try library.delete(
          entries: [stuck.id, gone.id], folders: [work], keepingContents: keepingContents)
      }
    }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(names(in: nil, of: library) == ["Work", "stuck"])
      #expect(names(in: work, of: library) == ["inside"])
    }
    try library.delete(
      entries: [stuck.id, gone.id], folders: [work], keepingContents: keepingContents)
    #expect(names(in: nil, of: library) == (keepingContents ? ["inside"] : []))
  }

  // MARK: What is asked before

  /// Guard the numbers a person is told before they agree: each Recording counts
  /// once, however deep it is and whether or not it was chosen itself too.
  @Test func countsWhatDeletingWouldTakeAway() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let inner = try library.makeFolder(named: "Inner", in: work)
    let empty = try library.makeFolder(named: "Empty", in: nil)
    let chosen = try await add(recording("chosen", level: 0.1), to: library, in: work)
    _ = try await add(recording("deep", level: 0.2), to: library, in: inner)
    let loose = try await add(recording("loose", level: 0.3), to: library, in: nil)

    #expect(
      library.deletion(entries: [chosen.id, loose.id], folders: [work, empty])
        == Deletion(entryCount: 2, folderCount: 2, innerEntryCount: 1, innerFolderCount: 1))
    #expect(
      library.deletion(entries: [loose.id], folders: [empty])
        == Deletion(entryCount: 1, folderCount: 1, innerEntryCount: 0, innerFolderCount: 0))
    #expect(
      library.deletion(entries: [], folders: [work, inner])
        == Deletion(entryCount: 0, folderCount: 2, innerEntryCount: 2, innerFolderCount: 0))
  }
}
