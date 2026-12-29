import Foundation
import TamlilCore
import Testing

/// Specify what a Summary is made from where the Speakers of a Transcript are known.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  /// Three lines of three Speakers, of whom voice 2 has the first.
  private var heard: [Segment] {
    [("בוקר טוב", 0.1), ("אני אביא לחם", 1.1), ("סגור", 2.1)].map { text, start in
      Segment(
        start: start, end: start + 0.8, text: text, words: [Word(start: start, text: text)])
    }
  }

  private var turns: [SpeakerTurn] {
    [2, 0, 1].enumerated().map { second, voice in
      SpeakerTurn(start: Double(second), end: Double(second + 1), voice: voice)
    }
  }

  private var plain: String { "בוקר טוב\nאני אביא לחם\nסגור" }

  /// Open a Library whose Summaries `writer` writes, with one finished Entry, whose Speakers were
  /// detected if it `detects` them.
  private func openWithEntry(
    writingWith writer: FakeWriter, detecting detects: Bool = true
  ) async throws -> (library: Library<FakeRecognizer>, id: Entry.ID) {
    let library = Library(
      directory: root.appending(path: "Library"),
      line: Line(scheduler: scheduler, speakers: FakeSpeakers(hearing: turns)) { [heard] in
        Transcriber(recognizer: FakeRecognizer(hearing: heard))
      }, writer: { writer })
    let addition = await library.add(
      try recording("meeting", seconds: 3),
      options: TranscriptionOptions(detectsSpeakers: detects))
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    try await wait { !library.isUnderway }
    #expect((library.labelling(of: entry.id) != nil) == detects)
    return (library, entry.id)
  }

  private func name(
    _ voice: Int, _ name: String, of id: UUID, in keeper: any RecordingKeeper
  ) throws {
    let labelling = try #require(keeper.labelling(of: id))
    #expect(try keeper.nameSpeaker(voice, as: name, in: labelling, of: id) != nil)
  }

  /// Merge the Speakers with these numbers.
  private func merge(
    _ one: Int, _ other: Int, of id: UUID, in keeper: any RecordingKeeper
  ) throws {
    let labelling = try #require(keeper.labelling(of: id))
    let speakers = try #require(keeper.transcript(of: id)).lines(labelledBy: labelling).speakers
      .map(\.speaker)
    let merged = try keeper.mergeSpeakers(
      #require(speakers.first { $0.number == one }),
      #require(speakers.first { $0.number == other }), in: labelling, of: id)
    #expect(merged != nil && merged != labelling)
  }

  /// Guard who said what: every line comes with the name of its Speaker, or their number, and a
  /// merged one is the same person on all of theirs.
  @Test func summarizesWithTheSpeakersThatAreShown() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let (library, id) = try await openWithEntry(writingWith: writer)

    library.summarize(id, description: nil)
    try await wait { writer.requests.count == 1 && !library.entries[0].summaryStage.isUnderway }
    try name(0, "דנה", of: id, in: library)
    try merge(1, 3, of: id, in: library)
    library.summarize(id, description: nil)
    try await wait { writer.requests.count == 2 && !library.entries[0].summaryStage.isUnderway }

    #expect(
      writer.requests.map(\.text) == [
        "דובר 1: בוקר טוב\nדובר 2: אני אביא לחם\nדובר 3: סגור",
        "דובר 1: בוקר טוב\nדנה: אני אביא לחם\nדובר 1: סגור",
      ])
  }

  /// Guard hidden Speakers, which mean the same here as everywhere: the text as if none had been
  /// detected, also when they have names.
  @Test func summarizesThePlainTextWhileSpeakersAreHidden() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let (library, id) = try await openWithEntry(writingWith: writer)
    try name(0, "דנה", of: id, in: library)
    library.includeSpeakers(false, in: id)

    library.summarize(id, description: nil)
    try await wait { library.entries[0].hasSummary }

    #expect(writer.requests.map(\.text) == [plain])
  }

  @Test func summarizesThePlainTextWithoutALabelling() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let (library, id) = try await openWithEntry(writingWith: writer, detecting: false)

    library.summarize(id, description: nil)
    try await wait { library.entries[0].hasSummary }

    #expect(writer.requests.map(\.text) == [plain])
  }

  /// Guard a Summary against what is said of the Speakers later, while it is being made and once
  /// it is saved, also after a restart.
  @Test func leavesASummaryAloneWhenSpeakersChange() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "דובר 2 יביא לחם.", holding: true)
    let (library, id) = try await openWithEntry(writingWith: writer)
    library.summarize(id, description: nil)
    for await _ in writer.held { break }
    try name(0, "דנה", of: id, in: library)
    writer.letThrough()
    try await wait { library.entries[0].hasSummary }
    let saved = try #require(library.summary(of: id))
    #expect(saved.text == "דובר 2 יביא לחם.")

    try name(0, "יואב", of: id, in: library)
    try merge(1, 2, of: id, in: library)

    #expect(library.summary(of: id) == saved)
    #expect(openLibraryWithoutAModel().summary(of: id) == saved)
    #expect(writer.requests.count == 1)
  }

  /// Guard an Unsaved Recording, whose Speakers can be named as well.
  @Test func summarizesAnUnsavedRecordingWithItsSpeakers() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let (library, _) = try await openWithEntry(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(
      recording("shared", level: 0.2, seconds: 3), to: unsaved,
      options: TranscriptionOptions(detectsSpeakers: true)
    ).id
    try await wait { unsaved.recordings.first?.speakers == .done }
    try name(0, "דנה", of: id, in: unsaved)

    unsaved.summarize(id, description: nil)
    try await wait { unsaved.recordings[0].hasSummary }

    #expect(
      writer.requests.map(\.text) == ["דובר 1: בוקר טוב\nדנה: אני אביא לחם\nדובר 3: סגור"])
  }

  /// Guard the length: 600 words is the most that a short Summary is made of, and the Speakers
  /// would make them more.
  @Test func leavesTheSpeakersOutOfTheLengthOfASummary() async throws {
    defer { removeRoot() }
    let long = Array(repeating: "מילה", count: 200).joined(separator: " ")
    let words = heard.map { segment in
      Segment(
        start: segment.start, end: segment.end, text: long,
        words: [Word(start: segment.start, text: long)])
    }
    let writer = FakeWriter(writing: "סיכום")
    let library = Library(
      directory: root.appending(path: "Library"),
      line: Line(scheduler: scheduler, speakers: FakeSpeakers(hearing: turns)) {
        Transcriber(recognizer: FakeRecognizer(hearing: words))
      }, writer: { writer })
    _ = await library.add(
      try recording("meeting", seconds: 3), options: TranscriptionOptions(detectsSpeakers: true))
    try await wait { !library.isUnderway }

    library.summarize(library.entries[0].id, description: nil)
    try await wait { library.entries[0].hasSummary }

    let request = try #require(writer.requests.first)
    #expect(request.text.hasPrefix("דובר 1: מילה"))
    #expect(request.wordLimit == 100)
  }

  // MARK: The offer to name them

  /// Guard when the question offers to name the Speakers: only while they are shown and one of
  /// them has no name. A merged one has the name of any of theirs.
  @Test func knowsWhetherASpeakerThatIsShownHasNoName() {
    let transcript = Transcript(segments: heard)
    var labelling = Labelling(models: FakeSpeakers().models, turns: turns)
    #expect(!transcript.lines().hasUnnamedSpeaker)
    #expect(transcript.lines(labelledBy: labelling).hasUnnamedSpeaker)

    labelling.name(2, "תמר")
    labelling.name(0, "דנה")
    #expect(transcript.lines(labelledBy: labelling).hasUnnamedSpeaker)

    let speakers = transcript.lines(labelledBy: labelling).speakers.map(\.speaker)
    var merged = labelling
    merged.merge(speakers[0], with: speakers[2])
    #expect(!transcript.lines(labelledBy: merged).hasUnnamedSpeaker)

    labelling.name(1, "יואב")
    #expect(!transcript.lines(labelledBy: labelling).hasUnnamedSpeaker)
  }
}
