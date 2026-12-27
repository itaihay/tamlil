import Foundation
import TamlilCore
import Testing

/// Specify the Summary of an Unsaved Recording: it goes wherever its Transcript goes.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift`
/// gives.
extension LibraryTests {
  // MARK: Making it

  /// Guard summarizing without saving: the Summary is made and kept, also when the app is
  /// closed, and no Entry comes of it.
  @Test func summarizesAnUnsavedRecording() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: " סיכום\n", reporting: [WriterUpdate(fractionRead: 0.5)], holding: true)
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let id = try await shareFinished(to: unsaved).id
    #expect(unsaved.recordings[0].canBeSummarized)
    #expect(!unsaved.recordings[0].hasSummary)

    unsaved.summarize(id, description: " שיחה ")
    #expect(unsaved.recordings[0].summaryText == "Waiting to be summarized")
    try await wait {
      unsaved.recordings[0].summaryStage == .making(SummaryUpdate(fraction: 0.4))
    }
    writer.letThrough()
    try await wait { unsaved.recordings[0].hasSummary }

    #expect(unsaved.recordings[0].summaryStage == .idle)
    for unsaved in [unsaved, openUnsaved(beside: openLibraryWithoutAModel())] {
      #expect(unsaved.recordings.map(\.hasSummary) == [true])
      let summary = try #require(unsaved.summary(of: id))
      #expect(summary.text == "סיכום")
      #expect(summary.description == "שיחה")
      #expect(summary.model == writer.model)
    }
    #expect(writer.requests.map(\.text) == ["בוקר טוב\nמה שלומך?"])
    #expect(library.entries.isEmpty)
  }

  /// Guard which are offered a Summary: only those with speech in them.
  @Test func offersNoSummaryWithoutSpeech() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibrary())

    let silence = try await shareFinished("silence", to: unsaved)

    #expect(!silence.canBeSummarized)
    unsaved.summarize(silence.id, description: nil)
    #expect(unsaved.recordings[0].summaryStage == .idle)
  }

  /// Guard a Recording shared before the model is on the phone, or before another is chosen:
  /// what writes its Summary is settled when that is asked for, and stays when it is saved.
  @Test func writesWithTheModelThereIsWhenItIsAskedFor() async throws {
    defer { removeRoot() }
    var writer: FakeWriter?
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line { [segments] in Transcriber(recognizer: FakeRecognizer(hearing: segments)) },
      writer: { writer })
    let unsaved = openUnsaved(beside: library)
    let id = try await shareFinished(to: unsaved).id
    unsaved.summarize(id, description: nil)
    #expect(unsaved.recordings[0].summaryStage == .idle)

    let first = FakeWriter(writing: "סיכום", model: "1", holding: true)
    writer = first
    unsaved.summarize(id, description: nil)
    for await _ in first.held { break }
    writer = FakeWriter(writing: "אחר", model: "2")
    _ = await unsaved.save(id)
    first.letThrough()
    try await wait { library.entries[0].hasSummary }
    #expect(library.summary(of: library.entries[0].id)?.model == first.model)
  }

  /// Guard cancelling, and a second try: what was there before stays.
  @Test func keepsTheOldSummaryWhenANewOneIsCancelled() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let unsaved = openUnsaved(beside: openLibrary(writingWith: writer))
    let id = try await shareFinished(to: unsaved).id
    unsaved.summarize(id, description: nil)
    for await _ in writer.held { break }
    unsaved.cancelSummary(id)
    #expect(unsaved.recordings[0].summaryStage == .ended(.cancelled))
    #expect(!unsaved.recordings[0].hasSummary)

    unsaved.summarize(id, description: "ישן")
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { unsaved.recordings[0].hasSummary }
    unsaved.summarize(id, description: "חדש")
    unsaved.cancelSummary(id)

    #expect(unsaved.recordings[0].summaryStage == .ended(.cancelled))
    #expect(unsaved.summary(of: id)?.description == "ישן")
  }

  @Test func saysThatTheSummaryOfAnUnsavedRecordingFailed() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibrary(writingWith: FakeWriter(writing: nil)))
    let id = try await shareFinished(to: unsaved).id

    unsaved.summarize(id, description: nil)

    try await wait { unsaved.recordings[0].summaryText == "Summary failed" }
    #expect(unsaved.summary(of: id) == nil)
  }

  // MARK: Saving it

  /// Guard the work already done: the new Entry has the Summary, with its description, from
  /// the start, and so has a Library opened later. A search that is on finds it.
  @Test func savesTheSummaryWithTheRecording() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "תקציב")
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    #expect(try await search(library, for: "תקציב").isEmpty)
    let id = try await shareFinished(to: unsaved).id
    unsaved.summarize(id, description: "שיחה")
    try await wait { unsaved.recordings[0].hasSummary }
    let summary = unsaved.summary(of: id)

    let entry = try await save(id, of: unsaved)

    #expect(entry.hasSummary)
    #expect(entry.summaryStage == .idle)
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.entries.map(\.hasSummary) == [true])
      #expect(library.summary(of: id) == summary)
    }
    #expect(writer.requests.count == 1)
    try await wait { library.searchResults?.entries.first?.written?.firstLine == "תקציב" }
  }

  /// Guard a Recording saved while its Summary is being made: that goes on in the Entry,
  /// which is the one to follow it, to finish it and to cancel it.
  @Test(arguments: [false, true])
  func goesOnWithTheSummaryInTheEntry(cancelling: Bool) async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [WriterUpdate(fractionRead: 0.5)], holding: true)
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let id = try await shareFinished(to: unsaved).id
    unsaved.summarize(id, description: "שיחה")
    let underway = SummaryStage.making(SummaryUpdate(fraction: 0.4))
    try await wait { unsaved.recordings[0].summaryStage == underway }

    let entry = try await save(id, of: unsaved)
    #expect(entry.summaryStage == underway)
    #expect(!entry.hasSummary)

    if cancelling {
      library.cancelSummary(id)
      #expect(library.entries[0].summaryStage == .ended(.cancelled))
      try await wait { writer.cancellations == 1 }
      #expect(library.summary(of: id) == nil)
    } else {
      writer.letThrough()
      try await wait { library.entries[0].hasSummary }
      #expect(library.entries[0].summaryStage == .idle)
      let summary = try #require(openLibraryWithoutAModel().summary(of: id))
      #expect(summary.text == "סיכום")
      #expect(summary.description == "שיחה")
    }
    #expect(writer.requests.count == 1)
  }

  /// Guard a Recording saved while its Summary waits behind other work: it keeps its turn,
  /// and is made in the Entry.
  @Test func keepsTheTurnOfASummaryThatWaits() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let other = try await addFinished("other", level: 0.1, to: library).id
    let id = try await shareFinished(to: unsaved).id
    library.summarize(other, description: "ראשון")
    for await _ in writer.held { break }
    unsaved.summarize(id, description: "שני")

    #expect(try await save(id, of: unsaved).summaryStage == .waiting)

    writer.letThrough()
    for await _ in writer.held { break }
    #expect(try entry(id, in: library).summaryStage == .making(SummaryUpdate(fraction: 0)))
    writer.letThrough()
    try await wait { library.entries.allSatisfy(\.hasSummary) }
    #expect(library.summary(of: id)?.description == "שני")
  }

  /// Guard a Summary that is being made again while the Recording is saved: the Entry has
  /// the old one until the new one is finished.
  @Test func savesTheOldSummaryWhileANewOneIsMade() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let id = try await shareFinished(to: unsaved).id
    unsaved.summarize(id, description: "ישן")
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { unsaved.recordings[0].hasSummary }
    unsaved.summarize(id, description: "חדש")
    for await _ in writer.held { break }
    #expect(unsaved.summary(of: id)?.description == "ישן")

    let entry = try await save(id, of: unsaved)
    #expect(entry.hasSummary)
    #expect(entry.summaryStage.isUnderway)
    #expect(library.summary(of: id)?.description == "ישן")

    writer.letThrough()
    try await wait { library.entries[0].summaryStage == .idle }
    #expect(library.summary(of: id)?.description == "חדש")
  }

  /// Guard a save that fails: the Summary stays, and one that is being made goes on where it
  /// was.
  @Test func goesOnWithTheSummaryWhenSavingFails() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let unsaved = openUnsaved(beside: openLibrary(writingWith: writer))
    let id = try await shareFinished(to: unsaved).id
    unsaved.summarize(id, description: nil)
    for await _ in writer.held { break }
    try Data().write(to: root.appending(path: "Library"))

    #expect(await unsaved.save(id) == .failed(.notSaved))
    writer.letThrough()
    try await wait { unsaved.recordings[0].hasSummary }

    #expect(unsaved.summary(of: id)?.text == "סיכום")
  }

  // MARK: Dismissing it

  /// Guard dismissing: the question names the Summary, one being made is stopped, and one that
  /// waits never begins.
  @Test func dismissesTheSummaryWithTheRecording() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    var ids: [UnsavedRecording.ID] = []
    for (index, name) in ["finished", "made", "waiting"].enumerated() {
      ids.append(
        try await shareFinished(name, level: Float(index + 1) / 10, to: unsaved).id)
    }
    for id in ids { unsaved.summarize(id, description: nil) }
    for await _ in writer.held { break }
    writer.letThrough()
    for await _ in writer.held { break }
    #expect(
      try recording(ids[0], in: unsaved).dismissal?.explanation
        == "It isn't saved to the Library. Its audio, transcript and summary will be removed "
        + "from Tamlil. This can't be undone.")

    for id in ids.reversed() { try unsaved.dismiss(id) }

    try await wait { writer.cancellations == 1 && library.aheadCount == 0 }
    #expect(writer.requests.count == 2)
    #expect(unsaved.recordings.isEmpty)
    #expect(unsaved.summary(of: ids[0]) == nil)
    #expect(library.entries.isEmpty)
  }
}
