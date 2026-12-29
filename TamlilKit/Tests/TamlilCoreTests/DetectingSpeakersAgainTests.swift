import Foundation
import Testing

import TamlilCore

/// Specify the number of Speakers that a person chooses for an Entry whose Speakers were detected
/// before it was kept what each voice sounds like, so that they have to be detected again.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private func entry(_ id: Entry.ID, of library: Library<FakeRecognizer>) throws -> Entry {
    try #require(library.entries.first { $0.id == id })
  }

  /// Who is heard in each line of the Entry `id`, by what they are called without "דובר".
  private func labels(of id: Entry.ID, in library: Library<FakeRecognizer>) -> [String] {
    library.transcript(of: id)?.lines(labelledBy: library.labelling(of: id))
      .compactMap { $0.speaker?.label.replacing("דובר ", with: "") } ?? []
  }

  private func openMeeting(
    hearing recognizer: FakeRecognizer? = nil, speakers: FakeSpeakers = Meeting.speakers(),
    inStretchesOf length: TimeInterval = 10
  ) -> Library<FakeRecognizer> {
    openLibrary(
      hearing: recognizer ?? FakeRecognizer(hearing: Meeting.segments), speakers: speakers,
      stretchLength: length)
  }

  /// Choose a number as the page does, which has read the Labelling before.
  private func choose(
    _ limit: Int?, of id: Entry.ID, in library: Library<FakeRecognizer>
  ) throws {
    let labelling = try #require(library.labelling(of: id))
    #expect(try library.limitSpeakers(to: limit, in: labelling, of: id)?.speakerLimit == limit)
  }

  /// Give a `name` to whoever is this `voice`.
  private func name(
    _ voice: Int, _ name: String, of id: Entry.ID, in library: Library<FakeRecognizer>
  ) throws {
    let labelling = try #require(library.labelling(of: id))
    #expect(try library.nameSpeaker(voice, as: name, in: labelling, of: id) != nil)
  }

  /// Take the Speakers of two lines, by their places, for one person.
  private func mergeSpeakers(
    ofLines one: Int, _ other: Int, of id: Entry.ID, in library: Library<FakeRecognizer>
  ) throws {
    let labelling = try #require(library.labelling(of: id))
    let lines = try #require(library.transcript(of: id)).lines(labelledBy: labelling)
    let merged = try library.mergeSpeakers(
      #require(lines[one].speaker), #require(lines[other].speaker), in: labelling, of: id)
    #expect(merged != nil && merged != labelling)
  }

  /// Leave an Entry on disk that an earlier version labelled: the meeting of `Meeting`, in which
  /// `speakers` heard who talks when. Of those Speakers the voice 1 is called "יואב", and 3 "תמר",
  /// and the first and the third line are merged.
  private func keepLabelledBefore(
    hearing speakers: FakeSpeakers = Meeting.speakers(), inStretchesOf length: TimeInterval = 10
  ) async throws -> Entry.ID {
    let library = openMeeting(speakers: speakers, inStretchesOf: length)
    let addition = await library.add(
      try recording("meeting", seconds: 30), options: TranscriptionOptions(detectsSpeakers: true))
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    try await wait { !library.isUnderway }
    try name(1, "יואב", of: entry.id, in: library)
    try name(3, "תמר", of: entry.id, in: library)
    try mergeSpeakers(ofLines: 0, 2, of: entry.id, in: library)
    let labellings = root.appending(path: "Library/Entries/\(entry.id.uuidString)/Labellings")
    let files = FileManager.default.enumerator(at: labellings, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "json" }
    try rewriteLabelling(in: #require(files?.first), asFormat: 3, without: ["stretches"])
    return entry.id
  }

  /// Who has each line before, with those names and that Merge.
  private var before: [String] { ["1", "יואב", "1", "תמר", "5", "6"] }

  /// Who has each once there are 3 at most.
  private var three: [String] { ["תמר", "יואב", "3", "תמר", "יואב", "3"] }

  // MARK: - Asking for it

  /// Guard the whole path: the number that was asked for is there when it is done, and changes at
  /// once from then on. The engine is asked for the same as ever, and the text is left alone.
  @Test func detectsSpeakersAgainForANumber() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let recognizer = FakeRecognizer(hearing: Meeting.segments)
    let engine = Meeting.speakers()
    let library = openMeeting(hearing: recognizer, speakers: engine)
    #expect(library.labelling(of: id)?.canLimitSpeakers == false)
    #expect(library.entries[0].canDetectSpeakersAgain)
    // It has its Speakers, so nothing else offers this.
    #expect(!library.entries[0].canDetectSpeakers)

    library.detectSpeakersAgain(of: id, atMost: 3)
    #expect(library.entries[0].speakers == .waiting)
    #expect(library.entries[0].options.speakerLimit == 3)
    #expect(!library.entries[0].canDetectSpeakersAgain)
    #expect(labels(of: id, in: library) == before)
    try await wait { !library.isUnderway && engine.requests.last == .release }

    for library in [library, openLibrary()] {
      #expect(library.entries[0].speakers == .done)
      #expect(labels(of: id, in: library) == three)
      let labelling = try #require(library.labelling(of: id))
      #expect(labelling.canLimitSpeakers && labelling.speakerLimit == 3)
      #expect(library.transcript(of: id) == Transcript(segments: Meeting.segments))
    }
    #expect(startCount(of: recognizer) == 0)
    #expect(engine.requests == [.search(0.5), .search(0.5), .search(0.5), .release])
    #expect(engine.stretchLengths == [10, 10, 10])

    try choose(5, of: id, in: library)
    #expect(labels(of: id, in: library) == ["תמר", "יואב", "3", "תמר", "4", "5"])
    // The names were there before the number, but the Merge is gone for good.
    try choose(nil, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "יואב", "3", "תמר", "5", "6"])
    // That was the last time that it had to be asked for.
    library.detectSpeakersAgain(of: id, atMost: 2)
    #expect(!library.isUnderway)
    #expect(engine.searches.count == 3)
  }

  /// Guard who is there: fewer than the number are not divided.
  @Test func splitsNobodyWhereFewerAreHeardAgain() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let library = openMeeting(speakers: Meeting.speakers(alike: true))
    library.detectSpeakersAgain(of: id, atMost: 5)
    try await wait { !library.isUnderway }
    #expect(library.labelling(of: id)?.speakerLimit == 5)
    #expect(Set(labels(of: id, in: library)).count == 3)
  }

  /// Guard the turn of those who were there first.
  @Test func waitsAtTheEndOfTheLineToDetectAgain() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let recognizer = FakeRecognizer(hearing: Meeting.segments, holdingFirstBlock: true)
    let engine = Meeting.speakers()
    let library = openMeeting(hearing: recognizer, speakers: engine)
    _ = try await add(recording("running", level: 0.2), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let next = try await add(recording("next", level: 0.3), to: library)
    library.detectSpeakersAgain(of: id, atMost: 3)
    #expect(try entry(id, of: library).stateText == "Waiting")
    #expect(library.aheadCount == 3)
    // Only the last one asked for counts, and there is one.
    library.detectSpeakersAgain(of: id, atMost: 2)
    #expect(library.aheadCount == 3)

    recognizer.letFirstBlockThrough()
    try await wait { !engine.searches.isEmpty }
    #expect(state(of: next, in: library) == .finished)
    try await wait { !library.isUnderway }
    #expect(labels(of: id, in: library) == three)
  }

  /// Guard an Entry on which something else is being done, and one with nothing to detect again.
  @Test func detectsNothingAgainWhereItCannot() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let recognizer = FakeRecognizer(hearing: Meeting.segments, holdingFirstBlock: true)
    let engine = Meeting.speakers()
    let library = openMeeting(hearing: recognizer, speakers: engine)
    for limit in [-1, 0, 1, 11] { library.detectSpeakersAgain(of: id, atMost: limit) }
    #expect(!library.isUnderway)

    library.transcribe(id, with: modelID("2"))
    #expect(!library.entries[0].canDetectSpeakersAgain)
    library.detectSpeakersAgain(of: id, atMost: 3)
    #expect(library.entries[0].speakers == .done)
    recognizer.letFirstBlockThrough()
    try await wait { !library.entries[0].anotherTranscription.isUnderway }
    #expect(library.entries[0].canDetectSpeakersAgain)

    // It has no Labelling, for which there is Detect Speakers.
    let unlabelled = try await add(recording("memo", level: 0.2), to: library)
    try await wait { !library.isUnderway }
    library.detectSpeakersAgain(of: unlabelled.id, atMost: 3)
    #expect(!library.isUnderway)
    #expect(engine.searches.isEmpty)
    #expect(library.entries.allSatisfy { $0.options.speakerLimit == nil })
  }

  // MARK: - When it does not come about

  /// How it can come to nothing.
  enum DetectionMishap: CaseIterable {
    case cancelledInLine, cancelled, interrupted, closed, failed, notSaved
  }

  /// Guard the Speakers that are there, with their names and Merges, against all of them. Trying
  /// again starts at once with the number that was chosen.
  @Test(arguments: DetectionMishap.allCases)
  func keepsTheSpeakersUntilThereAreNewOnes(_ mishap: DetectionMishap) async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let shown = openLibrary().labelling(of: id)
    let held = Meeting.speakers(failing: mishap == .failed, holding: true)
    let library = openMeeting(speakers: held)
    let labellings = root.appending(path: "Library/Entries/\(id.uuidString)/Labellings")
    let aside = root.appending(path: "Aside")
    library.detectSpeakersAgain(of: id, atMost: 3)
    if mishap == .cancelledInLine {
      library.cancel(id)
    } else {
      try await wait { held.searches.count == 1 }
      #expect(library.entries[0].speakers == .detecting)
      #expect(library.labelling(of: id) == shown)
    }
    switch mishap {
    case .cancelled: library.cancel(id)
    case .interrupted: scheduler.launch().onExpiry?()
    case .notSaved:
      // A file where the folder has to be, so that nothing can be written there.
      try FileManager.default.moveItem(at: labellings, to: aside)
      try Data().write(to: labellings)
    case .cancelledInLine, .closed, .failed: break
    }
    if mishap != .closed {
      for _ in 0..<3 { held.letThrough() }
      try await wait { !library.isUnderway }
    }
    if mishap == .notSaved {
      try FileManager.default.removeItem(at: labellings)
      try FileManager.default.moveItem(at: aside, to: labellings)
    }

    let expected: SpeakerState =
      switch mishap {
      case .cancelledInLine, .cancelled: .cancelled
      case .interrupted, .closed: .interrupted
      case .failed, .notSaved: .failed
      }
    let restarted = openMeeting()
    _ = openUnsaved(beside: restarted)
    #expect(!restarted.isUnderway)
    for library in mishap == .closed ? [restarted] : [library, restarted] {
      #expect(library.entries[0].speakers == expected)
      #expect(library.labelling(of: id) == shown)
      #expect(labels(of: id, in: library) == before)
      #expect(library.entries[0].canDetectSpeakers && library.entries[0].canDetectSpeakersAgain)
    }

    restarted.detectSpeakers(of: id)
    try await wait { !restarted.isUnderway }
    #expect(restarted.entries[0].speakers == .done)
    #expect(labels(of: id, in: restarted) == three)
    if mishap == .closed {
      // Only now, so that what was closed does not touch the files meanwhile.
      for _ in 0..<3 { held.letThrough() }
      try await wait { !library.isUnderway }
    }
  }

  /// Guard another number after a failure: it is the one that counts.
  @Test func asksForAnotherNumberAfterAFailure() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let failing = openMeeting(speakers: Meeting.speakers(failing: true))
    failing.detectSpeakersAgain(of: id, atMost: 5)
    try await wait { !failing.isUnderway }
    #expect(failing.entries[0].speakers == .failed)
    let library = openMeeting()
    library.detectSpeakersAgain(of: id, atMost: 3)
    try await wait { !library.isUnderway }
    #expect(library.labelling(of: id)?.speakerLimit == 3)
    #expect(labels(of: id, in: library) == three)
  }

  /// Guard one that was waiting when Tamlil was closed: it goes on by itself, with the number.
  @Test func detectsAgainForTheNumberAfterARestart() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let recognizer = FakeRecognizer(hearing: Meeting.segments, holdingFirstBlock: true)
    let closed = openMeeting(hearing: recognizer)
    _ = try await add(recording("running", level: 0.2), to: closed)
    for await _ in recognizer.firstBlockHeld { break }
    closed.detectSpeakersAgain(of: id, atMost: 3)

    let library = openMeeting()
    #expect(try entry(id, of: library).speakers == .waiting)
    #expect(try entry(id, of: library).options.speakerLimit == 3)
    #expect(labels(of: id, in: library) == before)
    _ = openUnsaved(beside: library)
    try await wait { !library.isUnderway }
    #expect(labels(of: id, in: library) == three)
    recognizer.letFirstBlockThrough()
    try await wait { !closed.isUnderway }
  }

  /// Guard one that was over when Tamlil was closed, though that was not written any more.
  @Test func isDoneIfTheNewSpeakersWereSavedBeforeARestart() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let closed = openMeeting()
    closed.detectSpeakersAgain(of: id, atMost: 3)
    try await wait { !closed.isUnderway }
    let details = root.appending(path: "Library/Entries/\(id.uuidString)/details.json")
    let written = try String(contentsOf: details, encoding: .utf8)
    let detecting = written.replacing(#""speakers":"done""#, with: #""speakers":"detecting""#)
    #expect(detecting != written)
    try Data(detecting.utf8).write(to: details)

    let library = openMeeting()
    #expect(library.entries[0].speakers == .done)
    #expect(labels(of: id, in: library) == three)
  }

  // MARK: - Names and Merges

  /// Guard the names where other Speakers are heard than before, also by newer models: each goes to
  /// whoever says most of the same.
  @Test(arguments: ["0", "1"])
  func takesTheNamesAlongWhenDetectingAgain(byModels commit: String) async throws {
    defer { removeRoot() }
    // The second voice, "יואב", has the second and the fourth line, and most of the fifth, but
    // says the most in the fourth.
    let turns = [
      SpeakerTurn(start: 0, end: 4.5, voice: 0), SpeakerTurn(start: 4.5, end: 10, voice: 1),
      SpeakerTurn(start: 10, end: 14, voice: 2), SpeakerTurn(start: 14, end: 23, voice: 1),
      SpeakerTurn(start: 23, end: 30, voice: 3),
    ]
    let former = FakeSpeakers(hearing: turns, models: commit)
    let id = try await keepLabelledBefore(hearing: former, inStretchesOf: 60)
    let shown = ["1", "יואב", "1", "יואב", "יואב", "תמר"]
    #expect(labels(of: id, in: openLibrary()) == shown)

    let library = openMeeting()
    library.detectSpeakersAgain(of: id, atMost: 10)
    try await wait { !library.isUnderway }
    #expect(library.labelling(of: id)?.models == Meeting.speakers().models)
    #expect(library.labelling(of: id)?.merges == [])
    #expect(labels(of: id, in: library) == ["1", "2", "3", "יואב", "5", "תמר"])
    try choose(3, of: id, in: library)
    #expect(labels(of: id, in: library) == ["יואב", "2", "תמר", "יואב", "2", "תמר"])
    try choose(nil, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "2", "3", "יואב", "5", "תמר"])
  }

  /// Guard what the person says of the Speakers while they are being detected again: that is what
  /// they see, so it is what counts.
  @Test func goesByWhatIsShownWhenItIsDone() async throws {
    defer { removeRoot() }
    let id = try await keepLabelledBefore()
    let held = Meeting.speakers(holding: true)
    let library = openMeeting(speakers: held)
    library.detectSpeakersAgain(of: id, atMost: 3)
    try await wait { held.searches.count == 1 }
    try name(1, "", of: id, in: library)
    try name(5, "דנה", of: id, in: library)
    try mergeSpeakers(ofLines: 1, 4, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "2", "1", "תמר", "2", "דנה"])
    for _ in 0..<3 { held.letThrough() }
    try await wait { !library.isUnderway }

    #expect(labels(of: id, in: library) == ["תמר", "2", "דנה", "תמר", "2", "דנה"])
    try choose(nil, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "2", "3", "תמר", "5", "דנה"])
  }
}
