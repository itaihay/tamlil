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
      line: Line(scheduler: scheduler) { Transcriber(recognizer: recognizer) }, writer: writer)
    let second = try await add(recording("second", level: 0.2), to: library)
    for await _ in recognizer.firstBlockHeld { break }

    library.summarize(first.id, description: nil)
    let third = try await add(recording("third", level: 0.3), to: library)
    try await Task.sleep(for: .milliseconds(50))
    #expect(try entry(first.id, in: library).summaryStage == .waiting)
    #expect(try entry(first.id, in: library).summaryText == "Waiting to be summarized")
    #expect(writer.requests.isEmpty)
    #expect(library.underwayCount == 3)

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
    try await wait { library.underwayCount == 0 }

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
      writer: FakeWriter(writing: "סיכום"))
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
    #expect(try !entry(first.id, in: library).hasSummary)

    try await wait { writer.requests.count == 2 }
    for await _ in writer.held { break }
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { library.underwayCount == 0 }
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

  /// Return what a search for `words` finds, once it is done.
  func found(_ words: String, in library: Library<FakeRecognizer>) async throws -> [FoundEntry] {
    library.search(for: words)
    try await wait { library.searchResults?.words.typed == words }
    return library.searchResults?.entries ?? []
  }

  /// Guard words that were never spoken: the Entry is found by the line of its Summary that
  /// has them, by the same rules as in a Transcript, and with no mark of a heading or a list.
  @Test func findsAnEntryByItsSummary() async throws {
    defer { removeRoot() }
    let library = openLibrary(
      writingWith: FakeWriter(writing: "## תקציר\nברכה.\n- דנה תזמין אוּלם, אולם גדול."))
    let id = try await addFinished(to: library).id
    library.summarize(id, description: nil)
    try await wait { library.entries[0].hasSummary }

    let found = try await found("אולמ", in: library)

    #expect(found.map(\.id) == [id])
    #expect(found.first?.spoken == nil)
    let written = try #require(found.first?.written)
    #expect(written.countText == "2 matches")
    #expect(written.line == "דנה תזמין אוּלם, אולם גדול.")
    #expect(written.line[written.range] == "אוּלם")
    #expect(library.searchResults?.matchCountText == "2 matches")
  }

  /// Guard an Entry in whose Transcript the words are: it is found by that, as without a
  /// Summary.
  @Test func findsAnEntryByItsTranscriptFirst() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "בוקר טוב, בוקר"))
    let id = try await addFinished(to: library).id
    let before = try await found("בוקר", in: library)
    library.search(for: "")
    library.summarize(id, description: nil)
    try await wait { library.entries[0].hasSummary }

    let after = try await found("בוקר", in: library)

    #expect(after.map(\.spoken) == before.map(\.spoken))
    #expect(after.first?.spoken?.count == 1)
    #expect(after.first?.written == nil)
  }

  /// Guard a search that is on while Summaries come, change and go.
  @Test func followsSummariesDuringASearch() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "ישן"))
    let id = try await addFinished(to: library).id
    #expect(try await found("ישן", in: library).isEmpty)

    library.summarize(id, description: nil)
    try await wait { library.searchResults?.entries.first?.written?.line == "ישן" }

    try library.delete(id)
    #expect(library.searchResults?.entries.isEmpty == true)
  }

  // MARK: Recordings that are not saved

  /// Guard a shared Recording: its Summary is made with nothing saved, and goes into the
  /// Entry with its description.
  @Test func savesTheSummaryOfASharedRecording() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "סיכום"))
    let transcript = Transcript(segments: segments)
    let unsaved = try #require(library.unsavedSummary(of: transcript))
    unsaved.summarize(description: " שיחה ")
    #expect(unsaved.stage == .waiting)
    try await wait { unsaved.summary != nil }
    #expect(unsaved.stage == .idle)
    #expect(!FileManager.default.fileExists(atPath: root.appending(path: "Library").path))

    let addition = await library.save(
      try recording("shared"), with: transcript, summary: unsaved, options: TranscriptionOptions())

    guard case .added(let entry) = addition else { throw CancellationError() }
    #expect(entry.hasSummary)
    let summary = try #require(openLibraryWithoutAModel().summary(of: entry.id))
    #expect(summary.text == "סיכום")
    #expect(summary.description == "שיחה")
  }

  /// Guard a Recording saved while its Summary is being made, which is then the Entry's to
  /// finish or to cancel.
  @Test(arguments: [false, true])
  func finishesTheSummaryOfASharedRecordingInItsEntry(cancelling: Bool) async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [WriterUpdate(fractionRead: 1, text: "סי")], holding: true)
    let library = openLibrary(writingWith: writer)
    let transcript = Transcript(segments: segments)
    let unsaved = try #require(library.unsavedSummary(of: transcript))
    unsaved.summarize(description: nil)
    for await _ in writer.held { break }

    _ = await library.save(
      try recording("shared"), with: transcript, summary: unsaved, options: TranscriptionOptions())
    // As its screen does when it closes.
    unsaved.cancel()
    #expect(library.entries[0].summaryStage.isUnderway)
    if cancelling {
      library.cancelSummary(library.entries[0].id)
      #expect(library.entries[0].summaryStage == .ended(.cancelled))
    } else {
      writer.letThrough()
      try await wait { library.entries[0].hasSummary }
      #expect(library.entries[0].summaryStage == .idle)
    }
  }

  /// Guard a shared Recording that is let go of, and one without speech.
  @Test func keepsNothingOfAnUnsavedSummary() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    #expect(library.unsavedSummary(of: Transcript(segments: [])) == nil)
    let unsaved = try #require(library.unsavedSummary(of: Transcript(segments: segments)))
    unsaved.summarize(description: nil)
    for await _ in writer.held { break }

    unsaved.cancel()

    #expect(unsaved.stage == .ended(.cancelled))
    try await wait { writer.cancellations == 1 }
    #expect(!FileManager.default.fileExists(atPath: root.appending(path: "Library").path))
  }
}
