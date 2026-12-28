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
  /// in the same places.
  private func openLibraryWithTwoModels(
    speakers: FakeSpeakers
  ) -> Library<FakeRecognizer> {
    let current = modelID("1")
    let others = [
      Segment(start: segments[0].start, end: segments[0].end, text: "ערב טוב"),
      Segment(start: segments[1].start, end: segments[1].end, text: "מה נשמע?"),
    ]
    let first = FakeRecognizer(hearing: segments)
    let second = FakeRecognizer(hearing: others)
    return Library(
      directory: root.appending(path: "Library"),
      line: Line(scheduler: scheduler, speakers: speakers, model: { current }) { model in
        Transcriber(recognizer: model == current ? first : second)
      })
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
}
