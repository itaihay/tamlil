import Foundation
import Testing

import TamlilCore

/// Specify making and keeping the Summary of an Entry.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift`
/// gives.
extension LibraryTests {
  /// Open the Library with a speech model that hears `segments`, and with `writer` to
  /// write its Summaries.
  func openLibrary(writingWith writer: FakeWriter) -> Library<FakeRecognizer> {
    Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line(scheduler: scheduler) { [segments] in
        Transcriber(recognizer: FakeRecognizer(hearing: segments))
      }, writer: writer)
  }

  /// Add a Recording and return its Entry once that is finished.
  func addFinished(
    _ name: String = "meeting", level: Float = 0.5, to library: Library<FakeRecognizer>
  ) async throws -> Entry {
    let id = try await add(recording(name, level: level), to: library).id
    try await wait { !library.isUnderway }
    return try entry(id, in: library)
  }

  func entry(_ id: Entry.ID, in library: Library<FakeRecognizer>) throws -> Entry {
    try #require(library.entries.first { $0.id == id })
  }

  // MARK: Making a Summary

  /// Guard the whole path: what is written of the Transcript is saved with the Entry, and
  /// is there after the app was closed.
  @Test func keepsTheSummaryOfAnEntry() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "## תקציר\nברכת בוקר.")
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id
    #expect(try !entry(id, in: library).hasSummary)
    #expect(library.summary(of: id) == nil)

    library.summarize(id, description: nil)
    try await wait { library.entries[0].hasSummary }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(try entry(id, in: library).hasSummary)
      let summary = try #require(library.summary(of: id))
      #expect(summary.text == "## תקציר\nברכת בוקר.")
      #expect(summary.model == writer.model)
      #expect(summary.template == SummaryTemplate.current.id)
      #expect(summary.description == nil)
      #expect(abs(summary.dateMade.timeIntervalSinceNow) < 60)
    }
    #expect(writer.requests.map(\.text) == ["בוקר טוב\nמה שלומך?"])
  }

  /// Guard the description: what the person wrote reaches the writer and is saved, and
  /// blanks are as good as nothing.
  @Test(arguments: [("  פגישת צוות\n", "פגישת צוות"), (" \n", nil)])
  func passesOnAndKeepsTheDescription(typed: String, kept: String?) async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id

    library.summarize(id, description: typed)
    try await wait { library.entries[0].hasSummary }

    #expect(writer.requests.map(\.description) == [kept])
    #expect(openLibraryWithoutAModel().summary(of: id)?.description == kept)
  }

  /// Guard what is seen meanwhile: how much was read, and no Summary before it is saved.
  @Test func tellsHowFarASummaryIs() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", reading: [0.25, 0.5], holding: true)
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id

    library.summarize(id, description: nil)
    #expect(try entry(id, in: library).summaryStage == .making(0))
    try await wait { library.entries[0].summaryStage == .making(0.5) }
    #expect(try !entry(id, in: library).hasSummary)
    #expect(try entry(id, in: library).state == .finished)

    writer.letThrough()
    try await wait { library.entries[0].hasSummary }
    #expect(try entry(id, in: library).summaryStage == .idle)
  }

  /// Guard against asking twice for the same Summary while it is being made.
  @Test func makesOneSummaryOfAnEntryAtATime() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id

    library.summarize(id, description: nil)
    for await _ in writer.held { break }
    library.summarize(id, description: "שוב")
    writer.letThrough()
    try await wait { library.entries[0].hasSummary }

    #expect(writer.requests.count == 1)
  }

  // MARK: Entries without a Summary

  /// Guard which Entries are offered a Summary: only those with a Transcript that has
  /// speech in it.
  @Test func offersSummariesOnlyOfSpeech() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let library = openLibrary(writingWith: writer)
    #expect(try await addFinished(to: library).canBeSummarized)

    let silent = openLibrary(hearing: FakeRecognizer())
    let quiet = try await addFinished("quiet", level: 0.1, to: silent)
    #expect(quiet.state == .finished)
    #expect(!quiet.canBeSummarized)

    let waiting = try await add(
      recording("waiting", level: 0.2), to: openLibraryWithoutAModel())
    #expect(!waiting.canBeSummarized)
  }

  @Test func leavesAnEntryWithoutSpeechAlone() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let library = Library<FakeRecognizer>(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line { Transcriber(recognizer: FakeRecognizer()) }, writer: writer)
    let id = try await addFinished(to: library).id

    library.summarize(id, description: nil)

    #expect(try entry(id, in: library).summaryStage == .idle)
    #expect(writer.requests.isEmpty)
  }

  /// Guard a cancelled Summary: it is over at once, nothing of it is kept, and it can be
  /// asked for again.
  @Test func cancelsASummary() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", reading: [0.5], holding: true)
    let library = openLibrary(writingWith: writer)
    let before = try await addFinished(to: library)
    library.summarize(before.id, description: nil)
    for await _ in writer.held { break }

    library.cancelSummary(before.id)

    #expect(try entry(before.id, in: library).summaryStage == .ended(.cancelled))
    #expect(openLibraryWithoutAModel().entries == [before])

    library.summarize(before.id, description: nil)
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { library.entries[0].hasSummary }
    #expect(try entry(before.id, in: library).summaryStage == .idle)
  }

  /// Guard a Summary that does not come about, also when what is written is blank: the
  /// Entry is as it was, and says why.
  @Test(arguments: [nil, " \n"])
  func saysThatASummaryFailed(script: String?) async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: script))
    let before = try await addFinished(to: library)

    library.summarize(before.id, description: nil)
    try await wait { library.entries[0].summaryStage == .ended(.notWritten) }

    #expect(library.summary(of: before.id) == nil)
    #expect(openLibraryWithoutAModel().entries == [before])
  }

  @Test func saysThatASummaryCouldNotBeSaved() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let before = try await addFinished(to: library)
    library.summarize(before.id, description: nil)
    for await _ in writer.held { break }

    let folder = root.appending(path: "Library/Entries/\(before.id.uuidString)")
    let aside = root.appending(path: "Aside")
    try FileManager.default.moveItem(at: folder, to: aside)
    writer.letThrough()
    try await wait { library.entries[0].summaryStage == .ended(.notSaved) }
    try FileManager.default.moveItem(at: aside, to: folder)

    #expect(openLibraryWithoutAModel().entries == [before])
  }

  /// Guard a file that cannot be understood: the Entry is there, as one without a Summary.
  @Test func passesOverADamagedSummary() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "סיכום"))
    let id = try await addFinished(to: library).id
    library.summarize(id, description: nil)
    try await wait { library.entries[0].hasSummary }

    let file = root.appending(path: "Library/Entries/\(id.uuidString)/Summary.json")
    try Data("{".utf8).write(to: file)

    let reopened = openLibraryWithoutAModel()
    #expect(try entry(id, in: reopened).canBeSummarized)
    #expect(try !entry(id, in: reopened).hasSummary)
  }

  // MARK: Deleting

  @Test func deletesTheSummaryWithItsEntry() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "סיכום"))
    let id = try await addFinished(to: library).id
    library.summarize(id, description: nil)
    try await wait { library.entries[0].hasSummary }

    try library.delete(id)

    #expect(try filesKept().isEmpty)
    #expect(library.summary(of: id) == nil)
  }

  /// Guard an Entry deleted while its Summary is made: the writer is stopped, and nothing
  /// of the Entry comes back.
  @Test func stopsTheSummaryOfADeletedEntry() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id
    library.summarize(id, description: nil)
    for await _ in writer.held { break }

    try library.delete(id)
    try await wait { writer.cancellations == 1 }

    #expect(library.entries.isEmpty)
    #expect(try filesKept().isEmpty)
  }
}
