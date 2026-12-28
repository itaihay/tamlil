import Foundation
import Testing

import TamlilCore

/// Specify how a Recording is searched for Speakers one Stretch at a time.
///
/// The Stretches here are 2 seconds long. They are part of `LibraryTests` for the reasons
/// `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var detecting: TranscriptionOptions { TranscriptionOptions(detectsSpeakers: true) }

  /// What the voice of each of three people sounds like, who are nothing alike.
  private static let people: [[Float]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]

  /// Hear the `turns` of one Stretch, given as when each starts and ends in it and which of the
  /// people it is.
  private func stretch(_ turns: (TimeInterval, TimeInterval, person: Int)...) -> StretchVoices {
    var people: [Int] = []
    for turn in turns where !people.contains(turn.person) { people.append(turn.person) }
    return StretchVoices(
      turns: turns.map { turn in
        SpeakerTurn(
          start: turn.0, end: turn.1, voice: people.firstIndex(of: turn.person) ?? 0)
      },
      embeddings: people.map { Self.people[$0] })
  }

  /// Detect the Speakers of a Recording of `seconds`, in which `script` is heard, and return them.
  private func labelling(
    ofSeconds seconds: Double, hearing script: [StretchVoices]
  ) async throws -> (labelling: Labelling?, speakers: FakeSpeakers) {
    let speakers = FakeSpeakers(inStretches: script)
    let line = Line(speakers: speakers, stretchLength: 2) { [segments] in
      Transcriber(recognizer: FakeRecognizer(hearing: segments))
    }
    let work = line.transcribe(
      try recording(UUID().uuidString, seconds: seconds), .atEnd, for: .shortcut,
      speakers: SpeakerRequest(isOn: true))
    guard case .finished(let transcribed) = await work.ending,
      case .found(let labelling) = transcribed.speakers
    else { return (nil, speakers) }
    return (labelling, speakers)
  }

  // MARK: - Dividing

  /// Guard the memory, which goes by the longest Stretch, and the last Stretch, which must be long
  /// enough to know somebody by.
  @Test(arguments: [
    [0.5], [2], [2.75], [2, 1], [2, 2], [2, 2.75], [2, 2, 2, 2, 2, 2, 2, 2, 2, 1],
  ])
  func dividesARecordingIntoStretches(of lengths: [Double]) async throws {
    defer { removeRoot() }
    let seconds = lengths.reduce(0, +)
    let script = lengths.map { _ in stretch((0, 0.4, person: 0)) }
    let (labelling, speakers) = try await labelling(ofSeconds: seconds, hearing: script)
    #expect(speakers.stretchLengths == lengths)
    #expect(labelling?.turns.map(\.start) == lengths.indices.map { 2 * TimeInterval($0) })
  }

  /// Guard the audio itself: every sample is searched once, in its order.
  @Test func hearsEachStretchFromWhereTheOneBeforeEnded() async throws {
    defer { removeRoot() }
    let levels: [Float] = [0.3, 0.2, 0.1]
    let written = try writeRecording(
      channels: [levels.flatMap { [Float](repeating: $0, count: 32_000) }], sampleRate: 16_000)
    let speakers = FakeSpeakers(inStretches: [])
    let line = Line(speakers: speakers, stretchLength: 2) { [segments] in
      Transcriber(recognizer: FakeRecognizer(hearing: segments))
    }
    _ = try await line.transcribe(
      rename(written, to: "levels.wav"), .atEnd, for: .shortcut,
      speakers: SpeakerRequest(isOn: true)
    ).ending
    #expect(speakers.searches == levels)
  }

  /// Guard the words at the end of a Stretch, by which it ends in a pause if there is one near.
  @Test func endsAStretchInAPause() async throws {
    defer { removeRoot() }
    // Silent from 1.75 to 2, and loud everywhere else.
    var samples = [Float](repeating: 0.5, count: 80_000)
    for index in 28_000..<32_000 { samples[index] = 0 }
    let written = try writeRecording(channels: [samples], sampleRate: 16_000)
    let speakers = FakeSpeakers(inStretches: [
      stretch((0, 1.8, person: 0)), stretch((0.1, 1, person: 0)), stretch(),
    ])
    let line = Line(speakers: speakers, stretchLength: 2) { [segments] in
      Transcriber(recognizer: FakeRecognizer(hearing: segments))
    }
    let work = line.transcribe(
      try rename(written, to: "pause.wav"), .atEnd, for: .shortcut,
      speakers: SpeakerRequest(isOn: true))
    guard case .finished(let transcribed) = await work.ending,
      case .found(let labelling) = transcribed.speakers
    else {
      Issue.record("No Speakers were detected")
      return
    }
    let ends = speakers.stretchLengths.reduce(into: [0.0]) { $0.append($0[$0.count - 1] + $1) }
    #expect(ends.count == 4)
    #expect(ends[1] > 1.8 && ends[1] < 1.95)
    #expect(ends[3] == 5)
    // The times go by where the Stretch really began.
    #expect(labelling.turns == [SpeakerTurn(start: 0, end: ends[1] + 1, voice: 0)])
  }

  // MARK: - Matching

  /// Guard the labels a person reads: one number for who speaks at the start and at the end, and
  /// for who is missing in between.
  @Test func givesAPersonOneNumberInAllStretches() async throws {
    defer { removeRoot() }
    let text = ["אחת", "שתיים", "שלוש", "ארבע", "חמש", "שש"]
    let segments = text.enumerated().map {
      Segment(start: TimeInterval($0.offset), end: TimeInterval($0.offset) + 0.8, text: $0.element)
    }
    let speakers = FakeSpeakers(inStretches: [
      stretch((0, 0.9, person: 2), (1, 1.9, person: 0)),
      stretch((0, 0.9, person: 0), (1, 1.9, person: 1)),
      stretch((0, 0.9, person: 1), (1, 1.9, person: 2)),
    ])
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: segments), speakers: speakers, stretchLength: 2)
    let added = await library.add(try recording("meeting", seconds: 6), options: detecting)
    try await wait { !library.isUnderway }

    guard case .added(let entry) = added else {
      Issue.record("Expected a new Entry, got \(added)")
      return
    }
    for library in [library, openLibrary()] {
      let lines = try #require(library.transcript(of: entry.id))
        .lines(labelledBy: library.labelling(of: entry.id))
      #expect(lines.map(\.text) == text)
      #expect(lines.map { $0.speaker?.number } == [1, 2, 2, 3, 3, 1])
    }
  }

  /// Guard a sentence that a Stretch ends in the middle of: no change of Speaker is made of it,
  /// and none of its words is lost or moved.
  @Test func makesATurnWholeThatIsCutByTheEndOfAStretch() async throws {
    defer { removeRoot() }
    let (found, _) = try await labelling(
      ofSeconds: 6,
      hearing: [
        stretch((0, 0.9, person: 0), (1, 1.9, person: 1)),
        stretch((0.1, 2, person: 1)),
        stretch((0, 0.7, person: 1), (0.8, 1.9, person: 0)),
      ])
    let labelling = try #require(found)
    #expect(
      labelling.turns == [
        SpeakerTurn(start: 0, end: 0.9, voice: 0), SpeakerTurn(start: 1, end: 4.7, voice: 1),
        SpeakerTurn(start: 4.8, end: 5.9, voice: 0),
      ])

    let words = [
      Word(start: 1.2, text: "אני"), Word(start: 1.9, text: " חושב"),
      Word(start: 2.05, text: " שכדאי"), Word(start: 3.98, text: " לצאת"),
      Word(start: 4.5, text: " מוקדם."),
    ]
    let said = "אני חושב שכדאי לצאת מוקדם."
    let transcript = Transcript(segments: [
      Segment(start: 1.2, end: 4.5, text: said, words: words)
    ])
    let lines = transcript.lines(labelledBy: labelling)
    #expect(lines.map(\.text) == [said])
    #expect(lines.map(\.start) == [1.2])
  }

  /// Guard two turns with a pause between them, and those of two people, against being taken for
  /// one that was cut.
  @Test func leavesTurnsApartThatWereNotCut() async throws {
    defer { removeRoot() }
    let (found, _) = try await labelling(
      ofSeconds: 6,
      hearing: [
        stretch((0, 1.5, person: 0)), stretch((0.5, 2, person: 0)), stretch((0, 1, person: 1)),
      ])
    #expect(
      found?.turns == [
        SpeakerTurn(start: 0, end: 1.5, voice: 0), SpeakerTurn(start: 2.5, end: 4, voice: 0),
        SpeakerTurn(start: 4, end: 5, voice: 1),
      ])
  }

  /// Guard a long silence: a Stretch in which nobody talks is no failure, unless all are so.
  @Test func goesOnPastAStretchInWhichNobodyTalks() async throws {
    defer { removeRoot() }
    let (found, _) = try await labelling(
      ofSeconds: 6,
      hearing: [stretch(), stretch(), stretch((0, 1, person: 0))])
    #expect(found?.turns == [SpeakerTurn(start: 4, end: 5, voice: 0)])
    let (none, speakers) = try await labelling(ofSeconds: 6, hearing: [])
    #expect(none == nil)
    #expect(speakers.searches.count == 3)
  }

  // MARK: - Progress and stopping

  /// Guard the signs of life, by which the background task goes on, and the one bar: it moves with
  /// every Stretch and within each, never goes back, and is full only at the end.
  @Test func movesOnWithEveryStretch() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(
      hearing: [SpeakerTurn(start: 0, end: 1, voice: 0)], reporting: [0.5])
    let line = Line(speakers: speakers, stretchLength: 2) { [segments] in
      Transcriber(recognizer: FakeRecognizer(hearing: segments))
    }
    // With its text there already, the bar is all for the Speakers.
    let work = line.transcribe(
      try recording("meeting", seconds: 8), .atEnd, for: .shortcut,
      speakers: SpeakerRequest(isOn: true), knowing: Transcript(segments: segments))
    var fractions: [Double] = []
    for await update in work.updates { fractions.append(update.fraction) }
    #expect(fractions == (0..<8).map { Double($0) / 8 })
  }

  /// Guard Cancel, which counts at once: the text stays, no other Stretch is begun, and the next
  /// Recording starts when the engine is done with the one in hand.
  @Test func stopsWithinOneStretchWhenCancelled() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let speakers = FakeSpeakers(
      hearing: [SpeakerTurn(start: 0, end: 1, voice: 0)], holding: true)
    let library = openLibrary(hearing: recognizer, speakers: speakers, stretchLength: 2)
    let added = await library.add(
      try recording("long", level: 0.1, seconds: 10), options: detecting)
    let next = try await add(recording("next", level: 0.2), to: library)
    guard case .added(let entry) = added else {
      Issue.record("Expected a new Entry, got \(added)")
      return
    }
    speakers.letThrough()
    try await wait {
      speakers.searches.count == 2 && library.transcript(of: entry.id) != nil
    }
    library.cancel(entry.id)
    let cancelled = try #require(library.entries.first { $0.id == entry.id })
    #expect(cancelled.speakers == .cancelled)
    #expect(!cancelled.isUnderway)
    #expect(library.transcript(of: entry.id) == Transcript(segments: segments))
    #expect(state(of: next, in: library) == .waiting)
    #expect(!recognizer.acceptedBlocks.contains { $0.samples.first == 0.2 })

    speakers.letThrough()
    try await wait { !library.isUnderway }
    #expect(state(of: next, in: library) == .finished)
    #expect(speakers.searches.count == 2)
    #expect(library.labelling(of: entry.id) == nil)
  }
}
