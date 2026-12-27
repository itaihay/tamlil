import Foundation
import TamlilCore
import Testing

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
      }, writer: { writer })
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
    let writer = FakeWriter(
      writing: "סיכום", reporting: [WriterUpdate(fractionRead: 0.5)], holding: true)
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id

    library.summarize(id, description: nil)
    #expect(try entry(id, in: library).summaryStage == .waiting)
    try await wait { library.entries[0].summaryStage == .making(SummaryUpdate(fraction: 0.4)) }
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

  /// Guard choosing another model: a Summary that waits keeps the one it was asked for with,
  /// and records it with the template that model writes by.
  @Test func keepsToTheWriterASummaryWasAskedForWith() async throws {
    defer { removeRoot() }
    let first = FakeWriter(writing: "ראשון", model: "1", holding: true)
    let second = FakeWriter(writing: "שני", model: "2", by: .short)
    var writer = first
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line { [segments] in Transcriber(recognizer: FakeRecognizer(hearing: segments)) },
      writer: { writer })
    let ids = [
      try await addFinished("one", level: 0.1, to: library).id,
      try await addFinished("two", level: 0.2, to: library).id,
      try await addFinished("three", level: 0.3, to: library).id,
    ]

    library.summarize(ids[0], description: nil)
    library.summarize(ids[1], description: nil)
    writer = second
    library.summarize(ids[2], description: nil)
    for _ in 1...2 {
      for await _ in first.held { break }
      first.letThrough()
    }
    try await wait { library.entries.allSatisfy(\.hasSummary) }

    let summaries = ids.map { library.summary(of: $0) }
    #expect(summaries.map { $0?.text } == ["ראשון", "ראשון", "שני"])
    #expect(summaries.map { $0?.model } == [first.model, first.model, second.model])
    #expect(
      summaries.map { $0?.template } == [
        SummaryTemplates.standard.summary.id, SummaryTemplates.standard.summary.id,
        SummaryTemplates.short.summary.id,
      ])
  }

  /// Guard a model that cannot be loaded: the Entry says so, and is otherwise as it was, with
  /// the Summary it had.
  @Test func saysThatTheModelCouldNotBeLoaded() async throws {
    defer { removeRoot() }
    let first = openLibrary(writingWith: FakeWriter(writing: "סיכום"))
    let id = try await addFinished(to: first).id
    first.summarize(id, description: nil)
    try await wait { first.entries[0].hasSummary }

    let library = openLibrary(
      writingWith: FakeWriter(writing: nil, failing: SummaryFailure.modelNotLoaded))
    library.summarize(id, description: nil)
    try await wait { library.entries[0].summaryStage == .ended(.modelNotLoaded) }

    #expect(
      SummaryFailure.modelNotLoaded.message.hasPrefix("The summary model couldn't be loaded."))
    #expect(try entry(id, in: library).summaryText == "Summary failed")
    #expect(try entry(id, in: library).state == .finished)
    #expect(library.summary(of: id)?.text == "סיכום")
  }

  /// Guard a phone without the model: nothing is asked for, and the Entry stays as it was.
  @Test func makesNoSummaryWhileThereIsNothingToWriteWith() async throws {
    defer { removeRoot() }
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line { [segments] in Transcriber(recognizer: FakeRecognizer(hearing: segments)) })
    let id = try await addFinished(to: library).id

    library.summarize(id, description: nil)

    #expect(try entry(id, in: library).summaryStage == .idle)
    #expect(!library.isUnderway)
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
      line: Line { Transcriber(recognizer: FakeRecognizer()) }, writer: { writer })
    let id = try await addFinished(to: library).id

    library.summarize(id, description: nil)

    #expect(try entry(id, in: library).summaryStage == .idle)
    #expect(writer.requests.isEmpty)
  }

  /// Guard a cancelled Summary: it is over at once, nothing of it is kept, and it can be
  /// asked for again.
  @Test func cancelsASummary() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [WriterUpdate(fractionRead: 0.5)], holding: true)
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
    #expect(library.entries[0].summaryText == "Summary failed")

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

  // MARK: Live text

  /// Guard the text on screen while it is written, of which nothing is left once the
  /// Summary is cancelled.
  @Test func showsWhatIsWrittenSoFar() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [WriterUpdate(fractionRead: 1, text: "סי")], holding: true)
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id

    library.summarize(id, description: nil)
    try await wait {
      if case .making(let update) = library.entries[0].summaryStage {
        update.text == "סי"
      } else {
        false
      }
    }
    library.cancelSummary(id)

    #expect(try entry(id, in: library).summaryStage == .ended(.cancelled))
    #expect(library.summary(of: id) == nil)
  }

  // MARK: In the Line

  /// Guard one thing at a time: a Summary waits for the Transcription that is running, and
  /// one asked for later waits for the Summary, in the order asked for.
  @Test func takesTurnsWithTranscriptions() async throws {
    defer { removeRoot() }
    let first = try await addFinished(
      "first", level: 0.1, to: openLibrary(writingWith: FakeWriter(writing: "")))
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line(scheduler: scheduler) { Transcriber(recognizer: recognizer) },
      writer: { writer })
    let second = try await add(recording("second", level: 0.2), to: library)
    for await _ in recognizer.firstBlockHeld { break }

    library.summarize(first.id, description: nil)
    let third = try await add(recording("third", level: 0.3), to: library)
    try await Task.sleep(for: .milliseconds(50))
    #expect(try entry(first.id, in: library).summaryStage == .waiting)
    #expect(try entry(first.id, in: library).summaryText == "Waiting to be summarized")
    #expect(writer.requests.isEmpty)
    #expect(library.aheadCount == 3)

    recognizer.letFirstBlockThrough()
    for await _ in writer.held { break }
    #expect(state(of: second, in: library) == .finished)
    #expect(state(of: third, in: library) == .waiting)
    #expect(try entry(first.id, in: library).summaryText == "Summarizing 0%")

    writer.letThrough()
    try await wait { !library.isUnderway }
    #expect(try entry(first.id, in: library).hasSummary)
    #expect(state(of: third, in: library) == .finished)
  }

  /// Guard several asked for one after another, and one of them cancelled while it waits.
  @Test func makesSeveralInOrderAndSkipsACancelledOne() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    var ids: [Entry.ID] = []
    for (index, name) in ["a", "b", "c"].enumerated() {
      ids.append(try await addFinished(name, level: Float(index + 1) / 10, to: library).id)
    }
    for (id, name) in zip(ids, ["a", "b", "c"]) { library.summarize(id, description: name) }
    for await _ in writer.held { break }

    library.cancelSummary(ids[1])
    #expect(try entry(ids[1], in: library).summaryStage == .ended(.cancelled))
    writer.letThrough()
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { library.aheadCount == 0 }

    #expect(writer.requests.map(\.description) == ["a", "c"])
    #expect(try ids.map { try entry($0, in: library).hasSummary } == [true, false, true])
  }

  /// Guard a Summary when no speech model can be loaded, which it has no need of.
  @Test func makesASummaryWithoutASpeechModel() async throws {
    defer { removeRoot() }
    let id = try await addFinished(to: openLibrary(writingWith: FakeWriter(writing: ""))).id
    let library = Library<FakeRecognizer>(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line { throw TranscriptionFailure.modelUnavailable },
      writer: { FakeWriter(writing: "סיכום") })
    _ = try await add(recording("waiting", level: 0.1), to: library)

    library.summarize(id, description: nil)
    try await wait { library.entries.contains { $0.hasSummary } }
  }

  /// Guard the background: a Summary asks for the task, reports to it, and is interrupted
  /// when the system ends it, while one that waits keeps its turn.
  @Test func goesOnInTheBackgroundUntilTheSystemEndsIt() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [WriterUpdate(fractionRead: 1)], holding: true)
    let library = openLibrary(writingWith: writer)
    let first = try await addFinished("first", level: 0.1, to: library)
    let second = try await addFinished("second", level: 0.2, to: library)
    let requests = scheduler.requests
    library.summarize(first.id, description: nil)
    library.summarize(second.id, description: nil)
    #expect(scheduler.requests == requests + 1)
    let task = scheduler.launch()
    try await wait { task.progress.completedUnitCount > 0 }

    task.onExpiry?()
    #expect(try entry(first.id, in: library).summaryStage == .ended(.interrupted))
    #expect(try entry(first.id, in: library).summaryText == "Summary interrupted")
    #expect(try !entry(first.id, in: library).hasSummary)

    try await wait { writer.requests.count == 2 }
    for await _ in writer.held { break }
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { library.aheadCount == 0 }
    #expect(try entry(second.id, in: library).hasSummary)
  }

  /// Guard a Summary that the app was closed on: its Entry is as it was.
  @Test func forgetsASummaryWhenTheAppIsClosed() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let before = try await addFinished(to: library)
    library.summarize(before.id, description: nil)
    for await _ in writer.held { break }

    #expect(openLibraryWithoutAModel().entries == [before])
    library.cancelSummary(before.id)
  }

  // MARK: Summarizing again

  /// Guard the old Summary: it can be read until the new one is saved, and stays when that
  /// is cancelled.
  @Test func keepsTheOldSummaryUntilTheNewOneIsSaved() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "ישן"))
    let id = try await addFinished(to: library).id
    library.summarize(id, description: "ראשון")
    try await wait { library.entries[0].hasSummary }

    let writer = FakeWriter(writing: "חדש", model: "2", holding: true)
    let updated = openLibrary(writingWith: writer)
    updated.summarize(id, description: "אבוד")
    for await _ in writer.held { break }
    #expect(updated.summary(of: id)?.text == "ישן")
    updated.cancelSummary(id)
    #expect(try entry(id, in: updated).hasSummary)
    #expect(updated.summary(of: id)?.description == "ראשון")

    updated.summarize(id, description: "שני")
    try await wait { writer.requests.count == 2 }
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { updated.entries[0].summaryStage == .idle }

    let summary = try #require(openLibraryWithoutAModel().summary(of: id))
    #expect(summary.text == "חדש")
    #expect(summary.model == writer.model)
    #expect(summary.description == "שני")
    // The details, the audio, the Transcript and one Summary.
    #expect(try filesKept().count == 4)
  }

  // MARK: Searching

  /// Make the Summary of the Entry `id` and return once it is saved.
  func makeSummary(of id: Entry.ID, in library: Library<FakeRecognizer>) async throws {
    library.summarize(id, description: nil)
    try await wait {
      library.entries.contains { $0.id == id && $0.hasSummary && $0.summaryStage == .idle }
    }
  }

  /// Guard words that nobody spoke: the Entry is found by the line of its Summary that has
  /// them, without the mark of a list, and by the same rules as in a Transcript.
  @Test func findsAnEntryByItsSummary() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "## תקציר\nברכת בוקר.\n- דנה תזמין אוּלם, אולם גדול.")
    let library = openLibrary(writingWith: writer)
    let id = try await addFinished(to: library).id
    try await makeSummary(of: id, in: library)

    let found = try await search(library, for: "אולמ")

    #expect(found.map(\.id) == [id])
    #expect(found.first?.spoken == nil)
    let written = try #require(found.first?.written)
    #expect(written.firstLine == "דנה תזמין אוּלם, אולם גדול.")
    #expect(written.firstLine[written.range] == "אוּלם")
    #expect(written.countText == "2 matches")
    #expect(library.searchResults?.spokenText == "1 recording, 2 matches")
  }

  /// Guard the lines of a Summary, which are not one text as those of a Transcript are.
  @Test func findsNoPhraseAcrossTheLinesOfASummary() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "- דנה תזמין\n- אולם גדול"))
    try await makeSummary(of: addFinished(to: library).id, in: library)

    #expect(try await search(library, for: "תזמין אולם").isEmpty)
  }

  /// Guard an Entry in whose Transcript the words are: its Summary changes nothing.
  @Test func findsAnEntryByItsTranscriptBeforeItsSummary() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "בוקר טוב, בוקר"))
    let id = try await addFinished(to: library).id
    try await makeSummary(of: id, in: library)

    let found = try await search(library, for: "בוקר")

    #expect(found.map(\.spoken?.firstSegment.text) == ["בוקר טוב"])
    #expect(found.first?.written == nil)
    #expect(library.searchResults?.matchCountText == "1 match")
  }

  /// Guard an Entry that has the words in its name: it is found by that, as without a
  /// Summary, until it is renamed.
  @Test func findsAnEntryByItsNameBeforeItsSummary() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "The budget"))
    let id = try await addFinished("Budget", to: library).id
    try await makeSummary(of: id, in: library)

    let found = try await search(library, for: "budget")

    #expect(found.map(\.nameRanges.count) == [1])
    #expect(found.first?.written == nil)
    #expect(library.searchResults?.matchCountText == nil)

    #expect(library.rename(id, to: "Meeting"))
    #expect(library.searchResults?.entries.first?.written?.firstLine == "The budget")
  }

  /// Guard a Summary that was saved before the app was last closed.
  @Test func findsAnEntryByItsSummaryAfterARestart() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "תקציב"))
    try await makeSummary(of: addFinished(to: library).id, in: library)

    let found = try await search(openLibraryWithoutAModel(), for: "תקציב")

    #expect(found.map(\.written?.firstLine) == ["תקציב"])
  }

  /// Guard a search that is on while a Summary is saved: the Entry joins the results
  /// without another search, and leaves them when it is deleted.
  @Test func followsASummaryThatIsSavedDuringASearch() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "תקציב"))
    let id = try await addFinished(to: library).id
    #expect(try await search(library, for: "תקציב").isEmpty)

    library.summarize(id, description: nil)
    try await wait { library.searchResults?.entries.first?.written?.firstLine == "תקציב" }

    try library.delete(id)
    #expect(library.searchResults?.entries.isEmpty == true)
  }

  /// Guard a search that has read a Summary which is then replaced.
  @Test func followsASummaryThatIsReplacedDuringASearch() async throws {
    defer { removeRoot() }
    let before = openLibrary(writingWith: FakeWriter(writing: "תקציב ישן"))
    let id = try await addFinished(to: before).id
    try await makeSummary(of: id, in: before)
    let library = openLibrary(writingWith: FakeWriter(writing: "תקציב חדש"))
    #expect(
      try await search(library, for: "תקציב").map(\.written?.firstLine) == ["תקציב ישן"])

    library.summarize(id, description: nil)
    try await wait { library.searchResults?.entries.first?.written?.firstLine == "תקציב חדש" }

    #expect(try await search(library, for: "ישן").isEmpty)
  }
}
