import Foundation
import Testing

@testable import TamlilCore

/// Specify the Speakers of a Recording that is transcribed with more than one speech model: who
/// speaks when is the same in each Transcript.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var turns: [SpeakerTurn] {
    [SpeakerTurn(start: 0, end: 0.25, voice: 1), SpeakerTurn(start: 0.25, end: 0.5, voice: 0)]
  }

  /// Open a Library with two speech models, "1" which is chosen and "2", which hear different words
  /// in the same places. With `another`, that is what the second hears with.
  private func openLibraryWithTwoModels(
    speakers: FakeSpeakers, another: FakeRecognizer? = nil
  ) -> Library<FakeRecognizer> {
    let current = modelID("1")
    let first = FakeRecognizer(hearing: timed(["בוקר טוב", "מה שלומך?"]))
    let second = another ?? FakeRecognizer(hearing: timed(["ערב טוב", "מה נשמע?"]))
    return Library(
      directory: root.appending(path: "Library"),
      line: Line(scheduler: scheduler, speakers: speakers, model: { current }) { model in
        Transcriber(recognizer: model == current ? first : second)
      })
  }

  /// Return the two Segments with these texts instead, each with the time of its words.
  private func timed(_ texts: [String]) -> [Segment] {
    zip(segments, texts).map { segment, text in
      Segment(
        start: segment.start, end: segment.end, text: text,
        words: text.split(separator: " ").map { Word(start: segment.start, text: String($0)) })
    }
  }

  private func text(of id: UUID, in keeper: any RecordingKeeper) -> String? {
    keeper.transcript(of: id)?.lines(labelledBy: keeper.labelling(of: id))
      .text(includingTimestamps: false)
  }

  private func addDetecting(to library: Library<FakeRecognizer>) async throws -> UUID {
    let addition = try await library.add(
      recording("meeting"), options: TranscriptionOptions(detectsSpeakers: true))
    guard case .added(let entry) = addition else { throw CancellationError() }
    return entry.id
  }

  private func waitForAnother(of id: UUID, in library: Library<FakeRecognizer>) async throws {
    try await wait { try! entry(id, in: library).anotherTranscription.isUnderway == false }
  }

  /// Guard the labels when another Transcript is made: they are in that too, without the audio
  /// being searched again, and also after a restart.
  @Test func labelsAnotherTranscriptWithoutDetectingAgain() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibraryWithTwoModels(speakers: speakers)
    let id = try await addDetecting(to: library)
    try await wait { !library.isUnderway }

    library.transcribe(id, with: modelID("2"))
    try await waitForAnother(of: id, in: library)
    #expect(try entry(id, in: library).speakers == .done)
    for library in [library, openLibraryWithTwoModels(speakers: speakers)] {
      #expect(text(of: id, in: library) == "דובר 1: ערב טוב\nדובר 2: מה נשמע?")
    }

    library.show(modelID("1"), in: id)
    #expect(text(of: id, in: library) == "דובר 1: בוקר טוב\nדובר 2: מה שלומך?")
    #expect(speakers.searches.count == 1)
  }

  /// Guard a Recording in which no Speakers were to be detected: another Transcript has none.
  @Test func labelsNoOtherTranscriptWhereNobodyWasDetected() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibraryWithTwoModels(speakers: speakers)
    let id = try await add(recording("memo"), to: library).id
    try await wait { !library.isUnderway }

    library.transcribe(id, with: modelID("2"))
    try await waitForAnother(of: id, in: library)
    #expect(text(of: id, in: library) == "ערב טוב\nמה נשמע?")
    #expect(try entry(id, in: library).speakers == nil)
    #expect(speakers.requests.isEmpty)
  }

  /// Guard a Recording whose Speakers are being detected, of which only one thing is done at a time.
  @Test func makesNoOtherTranscriptWhileSpeakersAreBeingDetected() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns, holding: true)
    let library = openLibraryWithTwoModels(speakers: speakers)
    let id = try await addDetecting(to: library)
    try await wait { speakers.searches.count == 1 }

    library.transcribe(id, with: modelID("2"))
    #expect(try entry(id, in: library).anotherTranscription == .none)
    speakers.letThrough()
    try await wait { !library.isUnderway }
    #expect(library.versions(of: id).count == 1)
    #expect(try entry(id, in: library).speakers == .done)
  }

  /// Guard detecting Speakers in a Recording that has two Transcripts, in what the person sees
  /// then: they may look at the other one meanwhile.
  @Test func labelsTheTranscriptThatIsShownByThen() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns, holding: true)
    let library = openLibraryWithTwoModels(speakers: speakers)
    let id = try await add(recording("memo"), to: library).id
    try await wait { !library.isUnderway }
    library.transcribe(id, with: modelID("2"))
    try await waitForAnother(of: id, in: library)

    library.detectSpeakers(of: id)
    try await wait { speakers.searches.count == 1 }
    library.show(modelID("1"), in: id)
    speakers.letThrough()
    try await wait { !library.isUnderway }
    #expect(text(of: id, in: library) == "דובר 1: בוקר טוב\nדובר 2: מה שלומך?")
    library.show(modelID("2"), in: id)
    #expect(text(of: id, in: library) == "דובר 1: ערב טוב\nדובר 2: מה נשמע?")
    #expect(speakers.searches.count == 1)
  }

  /// Guard a Recording that is transcribed again, of which only one thing is done at a time.
  @Test func detectsNoSpeakersWhileAnotherTranscriptIsMade() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let another = FakeRecognizer(hearing: timed(["ערב טוב", "מה נשמע?"]), holdingFirstBlock: true)
    let library = openLibraryWithTwoModels(speakers: speakers, another: another)
    let id = try await add(recording("memo"), to: library).id
    try await wait { !library.isUnderway }
    #expect(try entry(id, in: library).canDetectSpeakers)

    library.transcribe(id, with: modelID("2"))
    for await _ in another.firstBlockHeld { break }
    #expect(try !entry(id, in: library).canDetectSpeakers)
    library.detectSpeakers(of: id)
    #expect(try entry(id, in: library).speakers == nil)
    another.letFirstBlockThrough()
    try await waitForAnother(of: id, in: library)
    #expect(try entry(id, in: library).canDetectSpeakers)
    #expect(speakers.requests.isEmpty)
  }

  /// Guard the names a person gave, whichever Transcript they were looking at: before there was
  /// another, and in either of them since.
  @Test func namesSpeakersInEveryTranscript() async throws {
    defer { removeRoot() }
    let library = openLibraryWithTwoModels(speakers: FakeSpeakers(hearing: turns))
    let id = try await addDetecting(to: library)
    try await wait { !library.isUnderway }
    func name(_ voice: Int, _ name: String) throws {
      try library.nameSpeaker(voice, as: name, in: #require(library.labelling(of: id)), of: id)
    }

    try name(1, "דנה")
    library.transcribe(id, with: modelID("2"))
    try await waitForAnother(of: id, in: library)
    #expect(text(of: id, in: library) == "דנה: ערב טוב\nדובר 2: מה נשמע?")
    try name(0, "יואב")
    library.show(modelID("1"), in: id)
    #expect(text(of: id, in: library) == "דנה: בוקר טוב\nיואב: מה שלומך?")
    try name(1, "")
    library.show(modelID("2"), in: id)
    #expect(text(of: id, in: library) == "דובר 1: ערב טוב\nיואב: מה נשמע?")
  }

  /// Guard a Merge as the names are, and taking it back while the other Transcript is shown.
  @Test func mergesSpeakersInEveryTranscript() async throws {
    defer { removeRoot() }
    let library = openLibraryWithTwoModels(speakers: FakeSpeakers(hearing: turns))
    let id = try await addDetecting(to: library)
    try await wait { !library.isUnderway }
    library.transcribe(id, with: modelID("2"))
    try await waitForAnother(of: id, in: library)

    let labelling = try #require(library.labelling(of: id))
    let speakers = try #require(library.transcript(of: id)).lines(labelledBy: labelling).speakers
      .map(\.speaker)
    #expect(
      try library.mergeSpeakers(speakers[0], speakers[1], in: labelling, of: id) != nil)
    for model in ["1", "2"] {
      library.show(modelID(model), in: id)
      #expect(library.labelling(of: id)?.merges.count == 1)
    }
    library.show(modelID("1"), in: id)
    #expect(try library.separateSpeaker(0, in: labelling, of: id) != nil)
    library.show(modelID("2"), in: id)
    #expect(text(of: id, in: library) == "דובר 1: ערב טוב\nדובר 2: מה נשמע?")
  }
}
