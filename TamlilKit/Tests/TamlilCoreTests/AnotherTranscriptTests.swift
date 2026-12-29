import Foundation
import Testing

@testable import TamlilCore

/// Specify what comes of transcribing a Recording again, with another speech model or the same.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  /// Open the Library with two models, "1" which is chosen and "2", which hear different
  /// words. "2" hears with `other`, if that is given.
  private func openLibraryWithTwoModels(
    other: FakeRecognizer? = nil
  ) -> Library<FakeRecognizer> {
    let first = FakeRecognizer(hearing: [Segment(start: 0.1, end: 0.2, text: "ראשון")])
    let second =
      other ?? FakeRecognizer(hearing: [Segment(start: 0.1, end: 0.2, text: "שני")])
    let current = modelID("1")
    return Library(
      directory: root.appending(path: "Library"),
      line: Line(scheduler: scheduler, model: { current }) { model in
        Transcriber(recognizer: model == current ? first : second)
      })
  }

  private func heldRecognizer() -> FakeRecognizer {
    FakeRecognizer(
      hearing: [Segment(start: 0.1, end: 0.2, text: "שני")], holdingFirstBlock: true)
  }

  private func text(of id: UUID, in keeper: any RecordingKeeper) -> String? {
    keeper.transcript(of: id)?.text(includingTimestamps: false)
  }

  private func addFinished(to library: Library<FakeRecognizer>) async throws -> UUID {
    let id = try await add(recording("memo"), to: library).id
    try await wait { !library.isUnderway }
    return id
  }

  private func waitForAnother(of id: UUID, in library: Library<FakeRecognizer>) async throws {
    try await wait { try! entry(id, in: library).anotherTranscription.isUnderway == false }
  }

  /// Guard the comparison: the new Transcript is shown once it is there, the old one is kept,
  /// and the person can go back and forth, also after a restart.
  @Test func keepsATranscriptOfEachModel() async throws {
    defer { removeRoot() }
    let library = openLibraryWithTwoModels()
    let id = try await addFinished(to: library)
    #expect(try entry(id, in: library).shownModel == modelID("1"))
    #expect(library.versions(of: id).map(\.model) == [modelID("1")])

    library.transcribe(id, with: modelID("2"))
    #expect(try entry(id, in: library).anotherTranscription == .waiting)
    #expect(try entry(id, in: library).state == .finished)
    #expect(text(of: id, in: library) == "ראשון")
    try await waitForAnother(of: id, in: library)

    #expect(try entry(id, in: library).anotherTranscription == .none)
    #expect(try entry(id, in: library).shownModel == modelID("2"))
    #expect(try entry(id, in: library).openingLine == "שני")
    #expect(text(of: id, in: library) == "שני")
    #expect(Set(library.versions(of: id).map(\.model)) == [modelID("1"), modelID("2")])
    #expect(library.versions(of: id).allSatisfy { ($0.timeTaken ?? -1) >= 0 })

    library.show(modelID("1"), in: id)
    #expect(try entry(id, in: library).openingLine == "ראשון")
    for library in [library, openLibraryWithoutAModel()] {
      #expect(text(of: id, in: library) == "ראשון")
      #expect(library.versions(of: id).count == 2)
    }
  }

  /// Guard asking for the Transcript of a model that made none.
  @Test func showsNoTranscriptThatIsNotThere() async throws {
    defer { removeRoot() }
    let library = openLibraryWithTwoModels()
    let id = try await addFinished(to: library)

    library.show(modelID("2"), in: id)
    #expect(try entry(id, in: library).shownModel == modelID("1"))
  }

  /// Open the Library with one model, which hears what `speech` says at that moment.
  private func openLibrary(hearing speech: Speech) -> Library<FakeRecognizer> {
    openLibrary(hearing: FakeRecognizer(or: speech))
  }

  /// Guard Transcribe Again: what the same model hears now takes the place of what it heard
  /// before, which can be read until then, and the page is told.
  @Test func replacesTheTranscriptOfTheSameModel() async throws {
    defer { removeRoot() }
    let speech = Speech()
    speech.say([Segment(start: 0.1, end: 0.2, text: "לפני")], at: 0.5)
    let library = openLibrary(hearing: speech)
    let id = try await addFinished(to: library)
    let model = try #require(entry(id, in: library).shownModel)
    speech.say([Segment(start: 0.1, end: 0.2, text: "אחרי")], at: 0.5)

    library.transcribe(id, with: model)
    #expect(try entry(id, in: library).anotherTranscription == .waiting)
    #expect(try entry(id, in: library).anotherTranscriptCount == 0)
    #expect(text(of: id, in: library) == "לפני")
    try await waitForAnother(of: id, in: library)

    #expect(try entry(id, in: library).anotherTranscriptCount == 1)
    #expect(try entry(id, in: library).openingLine == "אחרי")
    for library in [library, openLibraryWithoutAModel()] {
      #expect(text(of: id, in: library) == "אחרי")
      #expect(library.versions(of: id).map(\.model) == [model])
    }
  }

  /// Guard a Transcript with words in it against one without any.
  @Test func keepsTheTranscriptWhenNothingIsHeardTheNextTime() async throws {
    defer { removeRoot() }
    let speech = Speech()
    speech.say([Segment(start: 0.1, end: 0.2, text: "לפני")], at: 0.5)
    let library = openLibrary(hearing: speech)
    let id = try await addFinished(to: library)
    speech.say([], at: 0.5)

    library.transcribe(id, with: try #require(entry(id, in: library).shownModel))
    try await waitForAnother(of: id, in: library)

    #expect(try entry(id, in: library).anotherTranscription == .failed(.nothingHeard))
    #expect(try entry(id, in: library).anotherTranscriptCount == 0)
    #expect(text(of: id, in: library) == "לפני")
  }

  /// Guard the Transcript that is there against another that fails, which says why.
  @Test func keepsTheTranscriptWhenAnotherFails() async throws {
    defer { removeRoot() }
    let library = openLibraryWithTwoModels(other: FakeRecognizer(failingFirstStream: true))
    let id = try await addFinished(to: library)

    library.transcribe(id, with: modelID("2"))
    try await waitForAnother(of: id, in: library)

    let failed = try entry(id, in: library)
    #expect(failed.anotherTranscription == .failed(.unreadableRecording))
    #expect(failed.anotherTranscriptionText == "Transcribing again failed")
    #expect(failed.state == .finished)
    #expect(text(of: id, in: library) == "ראשון")
    #expect(library.versions(of: id).count == 1)
  }

  /// Guard cancelling, which leaves everything as it was.
  @Test func cancelsAnotherTranscription() async throws {
    defer { removeRoot() }
    let other = heldRecognizer()
    let library = openLibraryWithTwoModels(other: other)
    let id = try await addFinished(to: library)

    library.transcribe(id, with: modelID("2"))
    for await _ in other.firstBlockHeld { break }
    #expect(try entry(id, in: library).anotherTranscription == .running(0))
    #expect(try entry(id, in: library).anotherTranscriptionText == "Transcribing again 0%")
    library.cancelAnotherTranscription(of: id)
    other.letFirstBlockThrough()
    try await waitForAnother(of: id, in: library)

    #expect(try entry(id, in: library).anotherTranscription == .none)
    #expect(library.versions(of: id).count == 1)
    #expect(text(of: id, in: library) == "ראשון")
  }

  /// Guard deleting an Entry meanwhile: nothing of it comes back.
  @Test func leavesNothingOfAnEntryThatIsDeletedMeanwhile() async throws {
    defer { removeRoot() }
    let other = heldRecognizer()
    let library = openLibraryWithTwoModels(other: other)
    let id = try await addFinished(to: library)
    library.transcribe(id, with: modelID("2"))
    for await _ in other.firstBlockHeld { break }

    try library.delete(id)
    other.letFirstBlockThrough()
    try await Task.sleep(for: .milliseconds(100))

    #expect(library.entries.isEmpty)
    #expect(try filesKept().isEmpty)
  }

  /// Guard saving a Recording meanwhile: the new Transcript is that of its Entry.
  @Test func goesOnWhenTheRecordingIsSaved() async throws {
    defer { removeRoot() }
    let other = heldRecognizer()
    let library = openLibraryWithTwoModels(other: other)
    let unsaved = openUnsaved(beside: library)
    let id = try await shareFinished(to: unsaved).id
    unsaved.transcribe(id, with: modelID("2"))
    for await _ in other.firstBlockHeld { break }

    _ = try await save(id, of: unsaved)
    #expect(try entry(id, in: library).anotherTranscription.isUnderway)
    other.letFirstBlockThrough()
    try await waitForAnother(of: id, in: library)

    #expect(text(of: id, in: library) == "שני")
    #expect(library.versions(of: id).count == 2)
  }

  /// Guard the search, which looks in the Transcript that is shown.
  @Test func searchesTheTranscriptThatIsShown() async throws {
    defer { removeRoot() }
    let library = openLibraryWithTwoModels()
    let id = try await addFinished(to: library)
    #expect(try await search(library, for: "ראשון").count == 1)

    library.transcribe(id, with: modelID("2"))
    try await waitForAnother(of: id, in: library)
    // The same words are searched for again by themselves, which takes a moment.
    try await wait { library.searchResults?.entries.isEmpty == true }
    #expect(try await search(library, for: "שני").count == 1)

    library.show(modelID("1"), in: id)
    #expect(try await search(library, for: "ראשון").count == 1)
  }
}

/// Specify how long a Transcription took, in words.
@Suite struct TranscriptVersionTests {
  @Test(arguments: [
    (nil, nil), (38.4, "took 38\u{A0}sec"), (134, "took 2:14\u{A0}min"),
    (3725, "took 1:02:05\u{A0}hr"),
  ] as [(TimeInterval?, String?)])
  func saysHowLongItTook(_ time: TimeInterval?, _ text: String?) {
    let model = ModelID(repository: "owner/model", commit: "1", variant: "int8")
    #expect(TranscriptVersion(model: model, timeTaken: time).timeTakenText == text)
  }
}
