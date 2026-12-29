import Foundation
import Testing

import TamlilCore

/// Specify the Tags that a person puts on Entries.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests` gives.
extension LibraryTests {
  /// Add one Recording for each of the `names` and return the new Entries.
  private func addEntries(
    _ names: String..., to library: Library<FakeRecognizer>
  ) async throws -> [Entry] {
    var added: [Entry] = []
    for name in names {
      // Any level will do that no other Recording of the test has.
      let level = Float(library.entries.count + 1) / 100
      added.append(try await add(recording(name, level: level), to: library))
    }
    return added
  }

  private func tags(of entry: Entry, in library: Library<FakeRecognizer>) -> [String]? {
    library.entries.first { $0.id == entry.id }?.tags.map(\.name)
  }

  /// Return the id of the Tag `name`. Testing has a `Tag` of its own.
  private func id(of name: String, in library: Library<FakeRecognizer>) throws -> TamlilCore.Tag.ID
  {
    try #require(library.tags.first { $0.name == name }).id
  }

  /// Return the names of the Entries that have all of the Tags `names`.
  private func entries(
    tagged names: String..., in library: Library<FakeRecognizer>
  ) throws -> [String] {
    library.entries(with: Set(try names.map { try id(of: $0, in: library) })).map(\.name)
  }

  // MARK: Putting on and taking off

  /// Guard a Tag's whole life: it comes with the first Entry that has it, stays
  /// when none does any more, and holds after a restart.
  @Test func keepsATagOnceAnEntryHadIt() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", to: library)
    #expect(library.tags.isEmpty)
    #expect(added.allSatisfy { $0.tags.isEmpty })

    try library.putTag(named: "Budget", on: [added[0].id])
    try library.putTag(named: "Client A", on: [added[0].id, added[1].id])

    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.tags.map(\.name) == ["Budget", "Client A"])
      #expect(tags(of: added[0], in: library) == ["Budget", "Client A"])
      #expect(tags(of: added[1], in: library) == ["Client A"])
    }

    try library.takeTag(id(of: "Budget", in: library), off: [added[0].id, added[1].id])
    try library.takeTag(id(of: "Client A", in: library), off: [added[0].id])

    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.tags.map(\.name) == ["Budget", "Client A"])
      #expect(tags(of: added[0], in: library) == [])
      #expect(tags(of: added[1], in: library) == ["Client A"])
    }
  }

  /// Guard the Tags against going with the only Entry that has them.
  @Test func keepsATagWhoseLastEntryIsDeleted() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", to: library)
    try library.putTag(named: "Shared", on: Set(added.map(\.id)))
    try library.putTag(named: "Alone", on: [added[0].id])

    try library.delete(added[0].id)

    #expect(library.tags.map(\.name) == ["Alone", "Shared"])
    #expect(openLibraryWithoutAModel().tags.map(\.name) == ["Alone", "Shared"])
  }

  /// Guard what a tap will do to several Entries: it depends on whether all of
  /// them have the Tag, or only some.
  @Test func tellsWhetherAllOrSomeEntriesHaveATag() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", "three", to: library)
    try library.putTag(named: "Work", on: [added[0].id])
    let work = try id(of: "Work", in: library)

    #expect(library.spread(of: work, over: [added[0].id]) == .all)
    #expect(library.spread(of: work, over: [added[0].id, added[1].id]) == .some)
    #expect(library.spread(of: work, over: [added[1].id, added[2].id]) == .none)

    try library.putTag(named: "Work", on: [added[0].id, added[1].id])
    #expect(library.spread(of: work, over: [added[0].id, added[1].id]) == .all)
    #expect(tags(of: added[2], in: library) == [])
  }

  // MARK: Names

  /// Guard one Tag against becoming two that look alike, in either language.
  @Test func usesTheTagThereIsWhateverTheCaseAndTheSpacesAround() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", to: library)
    try library.putTag(named: " \n Client A\n", on: [added[0].id])
    try library.putTag(named: "תקציב", on: [added[0].id])

    try library.putTag(named: "client a ", on: Set(added.map(\.id)))
    try library.putTag(named: " תקציב", on: [added[1].id])

    #expect(library.tags.count == 2)
    #expect(tags(of: added[0], in: library) == tags(of: added[1], in: library))
    #expect(library.tags.contains { $0.name == "Client A" })
  }

  /// Guard against a Tag without a name.
  @Test func refusesABlankTag() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", to: library)
    try library.putTag(named: "Work", on: [added[0].id])

    #expect(throws: TagFailure.blankName) { try library.putTag(named: " \n ", on: [added[0].id]) }
    #expect(throws: TagFailure.blankName) {
      try library.renameTag(id(of: "Work", in: library), to: " ")
    }
    #expect(library.tags.map(\.name) == ["Work"])
  }

  /// Guard the order, which is that of Folders, wherever Tags are listed.
  @Test func listsTagsByName() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", to: library)
    for name in ["Year 10", "שיעורים", "work", "בית", "Year 9", "Archive", "עבודה"] {
      try library.putTag(named: name, on: [added[0].id])
      try library.makeFolder(named: name, in: nil)
    }

    for library in [library, openLibraryWithoutAModel()] {
      let names = library.tags.map(\.name)
      #expect(names == library.folders(in: nil).map(\.name))
      #expect(
        names.filter { $0.first?.isASCII == true } == ["Archive", "work", "Year 9", "Year 10"])
      #expect(names.filter { $0.first?.isASCII == false } == ["בית", "עבודה", "שיעורים"])
      #expect(tags(of: added[0], in: library) == names)
    }
  }

  /// Guard what is offered while a name is typed: the Tags like it, and a new one
  /// only if there is none of that name.
  @Test func offersTheTagsThatMatchWhatIsTyped() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", to: library)
    for name in ["Client A", "Client B", "Budget", "תקציב"] {
      try library.putTag(named: name, on: [added[0].id])
    }

    #expect(library.tags(matching: " ").count == 4)
    #expect(library.newTag(named: " \n") == nil)
    #expect(library.tags(matching: " cLIENT ").map(\.name) == ["Client A", "Client B"])
    #expect(library.newTag(named: " cLIENT ")?.name == "cLIENT")
    #expect(library.tags(matching: "קציב").map(\.name) == ["תקציב"])
    #expect(library.tags(matching: "client a ").map(\.name) == ["Client A"])
    #expect(library.newTag(named: "client a ") == nil)
    #expect(library.tags(matching: "Client C").isEmpty)
  }

  // MARK: Finding by Tag

  /// Guard the list that takes the place of the Folders, and the Tags offered to
  /// narrow it, none of which would leave it empty.
  @Test func listsTheEntriesWithAllOfTheTags() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    let inner = try library.makeFolder(named: "Calls", in: work)
    let added = try await addEntries("one", "two", "three", "four", to: library)
    try library.putTag(named: "Client A", on: [added[0].id, added[1].id, added[2].id])
    try library.putTag(named: "Budget", on: [added[0].id, added[2].id])
    try library.putTag(named: "Lecture", on: [added[3].id])
    try library.move(entries: [added[2].id], folders: [], to: inner)
    try library.move(entries: [added[1].id], folders: [], to: work)

    #expect(try entries(tagged: "Client A", in: library) == ["three", "two", "one"])
    #expect(try entries(tagged: "Client A", "Budget", in: library) == ["three", "one"])
    #expect(try entries(tagged: "Client A", "Lecture", in: library).isEmpty)
    #expect(added.map { library.folderName(of: $0.id) } == [nil, "Work", "Calls", nil])

    let clientA = try id(of: "Client A", in: library)
    let lecture = try id(of: "Lecture", in: library)
    #expect(library.tags(alongside: []) == library.tags)
    #expect(library.tags(alongside: [clientA]).map(\.name) == ["Budget", "Client A"])
    #expect(library.tags(alongside: [lecture]).map(\.name) == ["Lecture"])
    // Those that were picked stay, even once they leave nothing.
    #expect(library.tags(alongside: [clientA, lecture]).map(\.name) == ["Client A", "Lecture"])
  }

  /// Guard a search with Tags picked: it finds only Entries that have them all,
  /// also when that changes meanwhile, and never a Tag's name.
  @Test func searchesOnlyTheEntriesWithTheTags() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    for name in ["one", "two", "three"] { try await save(name, saying: "שלום", in: library) }
    let ids = Dictionary(uniqueKeysWithValues: library.entries.map { ($0.name, $0.id) })
    let one = try #require(ids["one"])
    let two = try #require(ids["two"])
    try library.putTag(named: "Work", on: [one, two])
    try library.putTag(named: "Budget", on: [one])
    let work = try id(of: "Work", in: library)
    let budget = try id(of: "Budget", in: library)
    func found() -> [String]? { library.searchResults?.entries.map(\.entry.name) }

    #expect(try await search(library, for: "שלום").count == 3)
    #expect(try await search(library, for: "budget").isEmpty)

    library.search(for: "שלום", with: [work])
    try await wait { library.searchResults?.words.typed == "שלום" }
    #expect(found() == ["two", "one"])
    library.search(for: "שלום", with: [work, budget])
    #expect(found() == ["one"])
    try library.takeTag(budget, off: [one])
    #expect(found() == [])
    library.search(for: "שלום")
    #expect(found() == ["three", "two", "one"])
    #expect(library.searchResults?.entries.allSatisfy { $0.spoken != nil } == true)

    library.search(for: "")
    #expect(try await search(library, for: "שלום").count == 3)
  }

  // MARK: Changing a Tag everywhere

  /// Guard a rename: every Entry that has the Tag gets the new name, once it is
  /// in order again, and no other Entry is touched.
  @Test func renamesATagOnEveryEntry() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", "three", to: library)
    try library.putTag(named: "Bugdet", on: [added[0].id, added[1].id])
    try library.putTag(named: "Client", on: Set(added.map(\.id)))

    let renamed = try library.renameTag(id(of: "Bugdet", in: library), to: "\n The budget ")

    #expect(renamed?.name == "The budget")
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.tags.map(\.name) == ["Client", "The budget"])
      #expect(tags(of: added[0], in: library) == ["Client", "The budget"])
      #expect(tags(of: added[1], in: library) == ["Client", "The budget"])
      #expect(tags(of: added[2], in: library) == ["Client"])
    }
  }

  /// Guard changing only capitals: it is no other Tag's name, and stays the same
  /// Tag to whoever has picked it.
  @Test func changesTheCapitalsOfATag() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", to: library)
    try library.putTag(named: "client a", on: Set(added.map(\.id)))
    let old = try id(of: "client a", in: library)

    #expect(try library.renameTag(old, to: "Client A")?.id == old)

    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.tags.map(\.name) == ["Client A"])
      #expect(added.map { tags(of: $0, in: library) } == [["Client A"], ["Client A"]])
    }
  }

  /// Guard two Tags against becoming one unasked, and an Entry that had both
  /// against having the one twice.
  @Test func joinsTwoTagsOnlyWhenToldTo() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", "three", to: library)
    try library.putTag(named: "Money", on: [added[0].id, added[1].id])
    try library.putTag(named: "Budget", on: [added[1].id, added[2].id])
    let money = try id(of: "Money", in: library)
    let budget = try #require(library.tags.first)

    #expect(throws: TagFailure.nameTaken(budget)) { try library.renameTag(money, to: "budget ") }
    #expect(library.tags.map(\.name) == ["Budget", "Money"])

    #expect(try library.renameTag(money, to: "budget ", joining: true) == budget)
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.tags.map(\.name) == ["Budget"])
      #expect(added.map { tags(of: $0, in: library) } == [["Budget"], ["Budget"], ["Budget"]])
    }
  }

  /// Guard removing a Tag: it takes no Entry with it.
  @Test func removesATagFromEveryEntry() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("one", "two", to: library)
    try library.putTag(named: "Old", on: Set(added.map(\.id)))
    try library.putTag(named: "Kept", on: [added[0].id])

    try library.removeTag(id(of: "Old", in: library))

    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.tags.map(\.name) == ["Kept"])
      #expect(library.entries.map(\.name) == ["two", "one"])
    }
  }

  // MARK: Tags and everything else

  /// Guard a Transcription against its Entry being tagged while it runs or
  /// waits, and the Tags against the Transcription, a move and a rename.
  @Test func keepsTagsAndTranscriptionsApart() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let work = try library.makeFolder(named: "Work", in: nil)
    let running = try await add(recording("one", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let waiting = try await add(recording("two", level: 0.2), to: library)

    try library.putTag(named: "Budget", on: [running.id, waiting.id])
    #expect(library.entries.map(\.state) == [.waiting, .transcribing])
    try library.move(entries: [running.id], folders: [], to: work)
    #expect(library.rename(running.id, to: "Renamed"))
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(levelsHeard(by: recognizer) == [0.1, 0.2])
    #expect(library.transcript(of: running.id) == Transcript(segments: segments))
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.entries.map(\.state) == [.finished, .finished])
      #expect(try entries(tagged: "Budget", in: library) == ["two", "Renamed"])
    }
  }

  /// Guard the Tags of an Entry whose Transcription failed, through trying it
  /// again.
  @Test func keepsTheTagsOfAnEntryThatIsTriedAgain() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(failingFirstStream: true))
    let entry = try await add(recording("memo"), to: library)
    try await wait { state(of: entry, in: library) == .failed }

    try library.putTag(named: "Budget", on: [entry.id])
    library.tryAgain(entry.id)
    try await wait { state(of: entry, in: library) == .finished }

    #expect(tags(of: entry, in: library) == ["Budget"])
    #expect(openLibraryWithoutAModel().tags.map(\.name) == ["Budget"])
  }

  /// Guard what is already on people's phones: an Entry from before there were
  /// Tags has none, and can be given some.
  @Test func tagsAnEntrySavedBeforeThereWereTags() throws {
    defer { removeRoot() }
    let id = try saveEntryOfTheFirstVersion()
    let library = openLibraryWithoutAModel()
    #expect(library.entries.map(\.tags) == [[]])

    try library.putTag(named: "Old", on: [id])

    #expect(openLibraryWithoutAModel().entries.map { $0.tags.map(\.name) } == [["Old"]])
  }

  // MARK: Tags and the disk

  /// Guard a change that fails partway, for each of the four: every Entry is
  /// shown as it really is, and doing the same again finishes it.
  @Test func showsWhatWasTaggedWhenWritingFailsPartway() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    // The most recent is written first, so the older one is still to come.
    let added = try await addEntries("stuck", "written", to: library)
    let ids = Set(added.map(\.id))
    func check(stuck: [String], written: [String]) {
      for library in [library, openLibraryWithoutAModel()] {
        #expect(tags(of: added[0], in: library) == stuck)
        #expect(tags(of: added[1], in: library) == written)
      }
    }

    try withoutFiles(of: added[0]) {
      #expect(throws: TagFailure.notWritten) { try library.putTag(named: "Work", on: ids) }
    }
    check(stuck: [], written: ["Work"])
    try library.putTag(named: "Work", on: ids)
    check(stuck: ["Work"], written: ["Work"])

    let work = try id(of: "Work", in: library)
    try withoutFiles(of: added[0]) {
      #expect(throws: TagFailure.notWritten) { try library.renameTag(work, to: "Job") }
    }
    check(stuck: ["Work"], written: ["Job"])
    #expect(library.tags.map(\.name) == ["Job", "Work"])
    try library.renameTag(work, to: "Job", joining: true)
    check(stuck: ["Job"], written: ["Job"])

    let job = try id(of: "Job", in: library)
    try withoutFiles(of: added[0]) {
      #expect(throws: TagFailure.notWritten) { try library.takeTag(job, off: ids) }
    }
    check(stuck: ["Job"], written: [])
    try library.putTag(named: "Job", on: ids)
    try withoutFiles(of: added[0]) {
      #expect(throws: TagFailure.notWritten) { try library.removeTag(job) }
    }
    check(stuck: ["Job"], written: [])
    try library.removeTag(job)
    check(stuck: [], written: [])
  }

  /// Guard the one spelling of a Tag when only some Entries got its new capitals:
  /// it is still a single Tag, and doing the same again finishes it.
  @Test func keepsOneSpellingWhenChangingCapitalsFailsPartway() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let added = try await addEntries("stuck", "written", to: library)
    try library.putTag(named: "work", on: Set(added.map(\.id)))
    let work = try id(of: "work", in: library)

    try withoutFiles(of: added[0]) {
      #expect(throws: TagFailure.notWritten) { try library.renameTag(work, to: "Work") }
    }
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.tags.count == 1)
      #expect(added.map { tags(of: $0, in: library) } == [["Work"], ["Work"]])
    }

    try library.renameTag(work, to: "Work")
    try library.delete(added[1].id)
    #expect(openLibraryWithoutAModel().tags.map(\.name) == ["Work"])
  }
}
