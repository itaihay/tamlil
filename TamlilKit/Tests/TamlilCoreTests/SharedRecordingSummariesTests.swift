import Foundation
import TamlilCore
import Testing

/// Specify the Summary of a shared Recording that is not saved: it goes wherever its
/// Transcript goes.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift`
/// gives.
extension LibraryTests {
  private var transcript: Transcript { Transcript(segments: segments) }

  /// Hold shared Recordings beside the Library of the test.
  private func makeSharedRecordings() -> SharedRecordings {
    SharedRecordings(container: root, holding: root.appending(path: "Held"))
  }

  /// Share a Recording to Tamlil and return its held copy.
  private func share(_ name: String = "shared", with recordings: SharedRecordings) throws -> URL {
    recordings.receive(try recording(name))
    return try #require(recordings.takeArrivals().first)
  }

  /// Whether anything of a Summary is on disk, in the Library or beside a held copy.
  private func hasSummaryOnDisk() throws -> Bool {
    try FileManager.default.subpathsOfDirectory(atPath: root.path)
      .contains { $0.localizedCaseInsensitiveContains("summary") }
  }

  // MARK: Making it

  /// Guard summarizing without saving: the Summary is made and held, and neither an Entry
  /// nor a file comes of it.
  @Test func summarizesASharedRecordingWithoutSavingIt() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: " סיכום\n", reporting: [WriterUpdate(fractionRead: 0.5)], holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    #expect(unsaved.stage == .idle)

    unsaved.summarize(description: " שיחה ")
    #expect(unsaved.stage == .waiting)
    try await wait { unsaved.stage == .making(SummaryUpdate(fraction: 0.4)) }
    writer.letThrough()
    try await wait { unsaved.summary != nil }

    #expect(unsaved.stage == .idle)
    #expect(unsaved.summary?.text == "סיכום")
    #expect(unsaved.summary?.description == "שיחה")
    #expect(unsaved.summary?.model == writer.model)
    #expect(writer.requests.map(\.text) == ["בוקר טוב\nמה שלומך?"])
    #expect(library.entries.isEmpty)
    #expect(try !hasSummaryOnDisk())
  }

  // MARK: Saving it

  /// Guard the work already done: the new Entry has the Summary, with its description, from
  /// the start, and so has a Library opened later.
  @Test func savesTheSummaryWithTheRecording() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: "שיחה")
    try await wait { unsaved.summary != nil }

    let addition = await recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value

    guard case .added(let entry) = addition else { throw CancellationError() }
    #expect(entry.hasSummary)
    #expect(entry.summaryStage == .idle)
    #expect(unsaved.entry == entry.id)
    recordings.discard(held)
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.entries.map(\.hasSummary) == [true])
      #expect(library.summary(of: entry.id) == unsaved.summary)
    }
    #expect(writer.requests.count == 1)
  }

  /// Guard a Recording saved and closed while its Summary is being made: that goes on in the
  /// Entry, which is the one to follow it, to finish it and to cancel it.
  @Test(arguments: [false, true])
  func goesOnWithTheSummaryInTheEntry(cancelling: Bool) async throws {
    defer { removeRoot() }
    let writer = FakeWriter(
      writing: "סיכום", reporting: [WriterUpdate(fractionRead: 0.5)], holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: "שיחה")
    try await wait { unsaved.stage == .making(SummaryUpdate(fraction: 0.4)) }

    let saving = recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library)
    // As when its screen is closed before the audio is copied.
    recordings.discard(held)
    _ = await saving.value
    let id = try #require(library.entries.first?.id)
    #expect(library.entries[0].summaryStage == .making(SummaryUpdate(fraction: 0.4)))
    #expect(!library.entries[0].hasSummary)

    if cancelling {
      library.cancelSummary(id)
      #expect(library.entries[0].summaryStage == .ended(.cancelled))
      try await wait { writer.cancellations == 1 }
      #expect(try !hasSummaryOnDisk())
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

  /// Guard a Summary that is finished while the audio is being copied.
  @Test func keepsASummaryFinishedDuringTheSave() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let held = try recording("shared", seconds: 60)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: nil)
    for await _ in writer.held { break }

    let saving = recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library)
    writer.letThrough()
    _ = await saving.value

    try await wait { library.entries[0].hasSummary && library.entries[0].summaryStage == .idle }
    #expect(library.summary(of: library.entries[0].id)?.text == "סיכום")
  }

  /// Guard a Recording saved while its Summary waits behind other work: it keeps its turn,
  /// and is made in the Entry.
  @Test func keepsTheTurnOfASummaryThatWaits() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let other = try await addFinished("other", level: 0.1, to: library).id
    library.summarize(other, description: "ראשון")
    for await _ in writer.held { break }
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: "שני")

    _ = await recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value
    recordings.discard(held)
    let id = try #require(unsaved.entry)
    #expect(try entry(id, in: library).summaryStage == .waiting)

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
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: "ישן")
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { unsaved.summary != nil }
    unsaved.summarize(description: "חדש")
    for await _ in writer.held { break }
    #expect(unsaved.summary?.description == "ישן")

    _ = await recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value
    let id = try #require(unsaved.entry)
    #expect(library.summary(of: id)?.description == "ישן")
    #expect(library.entries[0].summaryStage.isUnderway)

    writer.letThrough()
    try await wait { library.entries[0].summaryStage == .idle }
    #expect(library.summary(of: id)?.description == "חדש")
  }

  /// Guard a search that is on while the Recording is saved: its Entry is found by the
  /// Summary it came with.
  @Test func findsTheSavedRecordingByItsSummary() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "תקציב"))
    let recordings = makeSharedRecordings()
    #expect(try await search(library, for: "תקציב").isEmpty)
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: nil)
    try await wait { unsaved.summary != nil }

    _ = await recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value

    try await wait { library.searchResults?.entries.first?.written?.firstLine == "תקציב" }
  }

  /// Guard an Entry that holds the same audio: saving adds nothing to it, the Summary
  /// included, which stays with the shared Recording.
  @Test func addsNothingToAnEntryThatIsThereAlready() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "סיכום"))
    let existing = try await addFinished("before", to: library)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: nil)
    try await wait { unsaved.summary != nil }

    let addition = await recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value

    #expect(addition == .alreadySaved(existing))
    #expect(library.entries == [existing])
    #expect(try !hasSummaryOnDisk())
    #expect(unsaved.entry == nil)
    #expect(unsaved.summary != nil)
  }

  /// Guard a save that fails: nothing is lost, and trying again keeps the Summary.
  @Test func keepsTheSummaryWhenSavingFails() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: "סיכום"))
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: nil)
    try await wait { unsaved.summary != nil }
    let obstacle = root.appending(path: "Library")
    try Data().write(to: obstacle)

    let first = await recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value
    #expect(first == .failed(.notSaved))
    #expect(unsaved.summary != nil)

    try FileManager.default.removeItem(at: obstacle)
    _ = await recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value
    #expect(library.entries.map(\.hasSummary) == [true])
  }

  // MARK: Leaving it

  /// Guard coming back to a Recording that is not saved: its Summary is still there, also
  /// one that was being made meanwhile, and another Recording has none of it.
  @Test func keepsTheSummaryUntilTheRecordingIsDiscarded() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    recordings.summary(of: held, with: transcript, by: library)?.summarize(description: "שיחה")
    for await _ in writer.held { break }

    let underway = try #require(recordings.summary(of: held, with: transcript, by: library))
    #expect(underway.stage.isUnderway)
    writer.letThrough()
    try await wait { underway.summary != nil }

    let returned = recordings.summary(of: held, with: transcript, by: library)
    #expect(returned?.summary?.text == "סיכום")
    #expect(returned?.summary?.description == "שיחה")
    let other = try share("other", with: recordings)
    #expect(recordings.summary(of: other, with: transcript, by: library)?.summary == nil)
  }

  /// Guard dismissing a Recording: a Summary being made is stopped, one that waits never
  /// begins, and nothing is left of either or of one that was finished.
  @Test func discardsTheSummaryWithTheRecording() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let files = try ["finished", "made", "waiting"].map { try share($0, with: recordings) }
    let summaries = try files.map {
      try #require(recordings.summary(of: $0, with: transcript, by: library))
    }
    for summary in summaries { summary.summarize(description: nil) }
    for await _ in writer.held { break }
    writer.letThrough()
    for await _ in writer.held { break }
    #expect(summaries.map(\.stage.isUnderway) == [false, true, true])

    for file in files.reversed() { recordings.discard(file) }

    #expect(summaries.map(\.stage.isUnderway) == [false, false, false])
    try await wait { writer.cancellations == 1 && library.aheadCount == 0 }
    #expect(writer.requests.count == 2)
    #expect(library.entries.isEmpty)
    #expect(try !hasSummaryOnDisk())
    #expect(recordings.summary(of: files[0], with: transcript, by: library)?.summary == nil)
  }

  /// Guard a Recording dismissed while it is being saved, when nothing is added: nobody is
  /// left to want its Summary.
  @Test func stopsTheSummaryWhenADismissedRecordingWasThereAlready() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let existing = try await addFinished("before", to: library)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: nil)
    for await _ in writer.held { break }

    let saving = recordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library)
    recordings.discard(held)
    _ = await saving.value

    try await wait { writer.cancellations == 1 }
    #expect(library.entries == [existing])
    #expect(try !hasSummaryOnDisk())
  }

  /// Guard the question before the page closes: a Summary counts from when it is asked for,
  /// and one that never came about does not.
  @Test func hasSomethingToLoseOnceASummaryIsAskedFor() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    #expect(!unsaved.isMadeOrUnderway)

    unsaved.summarize(description: nil)
    #expect(unsaved.isMadeOrUnderway)
    unsaved.cancel()
    #expect(!unsaved.isMadeOrUnderway)

    unsaved.summarize(description: nil)
    for await _ in writer.held { break }
    #expect(unsaved.isMadeOrUnderway)
    writer.letThrough()
    try await wait { unsaved.summary != nil }
    #expect(unsaved.isMadeOrUnderway)
  }

  // MARK: Without a Summary

  /// Guard cancelling, and a second try that fails: what was there before stays.
  @Test func keepsTheOldSummaryWhenANewOneIsCancelled() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))
    unsaved.summarize(description: nil)
    for await _ in writer.held { break }
    unsaved.cancel()
    #expect(unsaved.stage == .ended(.cancelled))
    #expect(unsaved.summary == nil)

    unsaved.summarize(description: "ישן")
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { unsaved.summary != nil }
    #expect(unsaved.stage == .idle)
    unsaved.summarize(description: "חדש")
    unsaved.cancel()

    #expect(unsaved.stage == .ended(.cancelled))
    #expect(unsaved.summary?.description == "ישן")
  }

  @Test func saysThatTheSummaryOfASharedRecordingFailed() async throws {
    defer { removeRoot() }
    let library = openLibrary(writingWith: FakeWriter(writing: nil))
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)
    let unsaved = try #require(recordings.summary(of: held, with: transcript, by: library))

    unsaved.summarize(description: nil)

    try await wait { unsaved.stage == .ended(.notWritten) }
    #expect(unsaved.summary == nil)
  }

  /// Guard which shared Recordings are offered a Summary: only those with speech in them,
  /// and only where there is something to write it with.
  @Test func offersNoSummaryWithoutSpeechOrAWriter() throws {
    defer { removeRoot() }
    let recordings = makeSharedRecordings()
    let held = try share(with: recordings)

    let writing = openLibrary(writingWith: FakeWriter(writing: "סיכום"))
    let silence = Transcript(segments: [])
    #expect(recordings.summary(of: held, with: silence, by: writing) == nil)
    #expect(recordings.summary(of: held, with: transcript, by: openLibrary()) == nil)
  }
}
