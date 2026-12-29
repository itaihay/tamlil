import Foundation
import TamlilCore
import Testing

/// Specify the Merges of Speakers through what is kept of a Recording.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var detecting: TranscriptionOptions { TranscriptionOptions(detectsSpeakers: true) }

  /// What is copied of the Recording `id` with its Speakers shown.
  private func text(of id: UUID, in keeper: any RecordingKeeper) -> String? {
    keeper.transcript(of: id)?.lines(labelledBy: keeper.labelling(of: id))
      .text(includingTimestamps: false)
  }

  /// Merge the Speakers with these numbers as the page does, which has read the lines before.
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
    #expect(merged == keeper.labelling(of: id))
  }

  private func separate(_ voice: Int, of id: UUID, in keeper: any RecordingKeeper) throws {
    let labelling = try #require(keeper.labelling(of: id))
    let separated = try keeper.separateSpeaker(voice, in: labelling, of: id)
    #expect(separated != nil && separated != labelling)
    #expect(separated == keeper.labelling(of: id))
  }

  private func name(
    _ voice: Int, _ name: String, of id: UUID, in keeper: any RecordingKeeper
  ) throws {
    let labelling = try #require(keeper.labelling(of: id))
    #expect(try keeper.nameSpeaker(voice, as: name, in: labelling, of: id) != nil)
  }

  /// Open a Library with one Entry in which the four of `FourSpeakers` were detected.
  private func openLabelled() async throws -> (library: Library<FakeRecognizer>, id: Entry.ID) {
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: FourSpeakers.segments),
      speakers: FakeSpeakers(hearing: FourSpeakers.turns))
    let addition = await library.add(try recording("meeting", seconds: 6), options: detecting)
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    try await wait { !library.isUnderway }
    #expect(text(of: entry.id, in: library) == FourSpeakers.detected)
    return (library, entry.id)
  }

  /// Where the one Labelling of the Entry `id` is saved.
  private func labellingFile(of id: Entry.ID) throws -> URL {
    let labellings = root.appending(path: "Library/Entries/\(id.uuidString)/Labellings")
    let files = FileManager.default.enumerator(at: labellings, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }
    return try #require(files?.first { $0.pathExtension == "json" })
  }

  /// Guard the whole path: all lines change at once, everyone else keeps their number, and what
  /// was detected stays, also after a restart, from where it can be taken back.
  @Test func mergesTwoSpeakersAndSeparatesThemAgain() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    let detected = try #require(library.labelling(of: id))
    try merge(3, 2, of: id, in: library)

    let merged = """
      דובר 1: בוקר טוב
      דובר 2: מה שלומך היום? הכול בסדר
      דובר 4: אז נתחיל
      דובר 2: רגע אחד
      דובר 1: כן בטח
      """
    for library in [library, openLibrary()] {
      #expect(text(of: id, in: library) == merged)
      let labelling = try #require(library.labelling(of: id))
      #expect(labelling.isSameDetection(as: detected))
      #expect(library.transcript(of: id) == Transcript(segments: FourSpeakers.segments))
    }

    let reopened = openLibrary()
    try separate(2, of: id, in: reopened)
    for library in [reopened, openLibrary()] {
      #expect(text(of: id, in: library) == FourSpeakers.detected)
      #expect(library.labelling(of: id) == detected)
    }
  }

  /// Guard the names of three Speakers, one after another merged and given a name together, with a
  /// restart between every two steps.
  @Test func keepsTheNamesBeneathAMergeOnDisk() async throws {
    defer { removeRoot() }
    let (_, id) = try await openLabelled()
    try name(0, "יואב", of: id, in: openLibrary())
    try name(1, "תמר", of: id, in: openLibrary())
    let named = text(of: id, in: openLibrary())
    try merge(1, 4, of: id, in: openLibrary())
    #expect(text(of: id, in: openLibrary())?.hasPrefix("תמר: בוקר טוב\nיואב: ") == true)
    try merge(2, 1, of: id, in: openLibrary())
    try name(3, "דנה", of: id, in: openLibrary())
    #expect(
      text(of: id, in: openLibrary()) == """
        דנה: בוקר טוב
        דנה: מה שלומך היום?
        דובר 3: הכול בסדר
        דנה: אז נתחיל
        דובר 3: רגע אחד
        דנה: כן בטח
        """)
    try separate(1, of: id, in: openLibrary())
    #expect(
      text(of: id, in: openLibrary()) == """
        דנה: בוקר טוב
        דנה: מה שלומך היום?
        דובר 3: הכול בסדר
        תמר: אז נתחיל
        דובר 3: רגע אחד
        דנה: כן בטח
        """)
    try separate(0, of: id, in: openLibrary())
    #expect(text(of: id, in: openLibrary()) == named)
  }

  /// Guard a full phone: the person is told, and everybody is who they were.
  @Test func changesNothingWhenAMergeCannotBeSaved() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try merge(1, 2, of: id, in: library)
    let labelling = try #require(library.labelling(of: id))
    let speakers = try #require(library.transcript(of: id)).lines(labelledBy: labelling).speakers

    // As for a name, in `NamingSpeakersTests.swift`.
    let file = try labellingFile(of: id)
    try FileManager.default.moveItem(
      at: file, to: file.deletingLastPathComponent().appending(path: "moved.json"))
    try FileManager.default.createDirectory(
      at: file.appending(path: "taken"), withIntermediateDirectories: true)
    #expect(throws: (any Error).self) {
      try library.mergeSpeakers(speakers[0].speaker, speakers[1].speaker, in: labelling, of: id)
    }
    #expect(throws: (any Error).self) {
      try library.separateSpeaker(0, in: labelling, of: id)
    }
    #expect(library.labelling(of: id) == labelling)
  }

  /// Guard Merges as names are: against Speakers that are detected again although they have been,
  /// and against a voice that is somebody else the next time.
  @Test(arguments: [true, false])
  func keepsMergesOnlyIfTheSameIsHeardAgain(hearingTheSame isSame: Bool) async throws {
    defer { removeRoot() }
    let (closed, id) = try await openLabelled()
    try merge(1, 2, of: id, in: closed)
    let shown = try #require(closed.labelling(of: id))
    let speakers = try #require(closed.transcript(of: id)).lines(labelledBy: shown).speakers

    let details = root.appending(path: "Library/Entries/\(id.uuidString)/details.json")
    let interrupted = try String(contentsOf: details, encoding: .utf8)
      .replacing(#""speakers":"done""#, with: #""speakers":"interrupted""#)
    try Data(interrupted.utf8).write(to: details)
    let swapped = FourSpeakers.turns.map {
      SpeakerTurn(start: $0.start, end: $0.end, voice: 3 - $0.voice)
    }
    let engine = FakeSpeakers(hearing: isSame ? FourSpeakers.turns : swapped)
    let library = openLibrary(speakers: engine)
    library.detectSpeakers(of: id)
    try await wait { !library.isUnderway }
    #expect(engine.searches.count == 1)
    if isSame {
      #expect(library.labelling(of: id) == shown)
    } else {
      #expect(text(of: id, in: library) == FourSpeakers.detected)
    }

    // A page that still shows what was heard before.
    let merged = try library.mergeSpeakers(
      speakers[0].speaker, speakers[1].speaker, in: shown, of: id)
    let separated = try library.separateSpeaker(0, in: shown, of: id)
    #expect((merged != nil) == isSame && (separated != nil) == isSame)
    if !isSame { #expect(text(of: id, in: library) == FourSpeakers.detected) }
  }

  /// Guard what was saved by the version before there were Merges, with its names.
  @Test func readsALabellingFromBeforeThereWereMerges() async throws {
    defer { removeRoot() }
    let (closed, id) = try await openLabelled()
    try name(0, "יואב", of: id, in: closed)
    let file = try labellingFile(of: id)
    let old = try String(contentsOf: file, encoding: .utf8)
      .replacing(#""formatVersion":3"#, with: #""formatVersion":2"#)
      .replacing(#/"merges":\[\],?/#, with: "")
      .replacing(",}", with: "}")
    #expect(!old.contains("merges") && old.contains(#""formatVersion":2"#))
    try Data(old.utf8).write(to: file)

    let library = openLibrary()
    #expect(library.labelling(of: id)?.names == [0: "יואב"])
    try merge(1, 2, of: id, in: library)
    #expect(text(of: id, in: openLibrary())?.hasPrefix("יואב: בוקר טוב\nיואב: מה") == true)
  }

  /// Guard Merges on their way into the Library, where they can still be taken back.
  @Test func savesTheMergesOfASharedRecording() async throws {
    defer { removeRoot() }
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: FourSpeakers.segments),
      speakers: FakeSpeakers(hearing: FourSpeakers.turns))
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("meeting", seconds: 6), to: unsaved, options: detecting).id
    try await wait { isIdle(library, unsaved) }
    try merge(1, 2, of: id, in: unsaved)
    try merge(1, 4, of: id, in: unsaved)
    try separate(1, of: id, in: unsaved)
    let merged = FourSpeakers.detected.replacing("דובר 2", with: "דובר 1")
    let reopened = openUnsaved(beside: library)
    for keeper in [unsaved, reopened] { #expect(text(of: id, in: keeper) == merged) }

    _ = try await save(id, of: reopened)
    for library in [library, openLibrary()] { #expect(text(of: id, in: library) == merged) }
    try separate(0, of: id, in: library)
    #expect(text(of: id, in: openLibrary()) == FourSpeakers.detected)
  }
}

/// Hold a talk of four Speakers. Those with the numbers 1 to 4 are the voices 3, 0, 2 and 1.
private enum FourSpeakers {
  /// The second Segment is split between Speakers 2 and 3.
  static let segments = [
    segment(("בוקר", 0.1), (" טוב", 0.5)),
    segment(("מה", 1.1), (" שלומך", 1.4), (" היום?", 1.7), (" הכול", 2.2), (" בסדר", 2.6)),
    segment(("אז", 3.1), (" נתחיל", 3.5)),
    segment(("רגע", 4.1), (" אחד", 4.5)),
    segment(("כן", 5.1), (" בטח", 5.5)),
  ]

  static let turns = [3, 0, 2, 1, 2, 3].enumerated().map { second, voice in
    SpeakerTurn(start: Double(second), end: Double(second + 1), voice: voice)
  }

  /// What is copied before any Merge.
  static let detected = """
    דובר 1: בוקר טוב
    דובר 2: מה שלומך היום?
    דובר 3: הכול בסדר
    דובר 4: אז נתחיל
    דובר 3: רגע אחד
    דובר 1: כן בטח
    """

  private static func segment(_ words: (text: String, start: TimeInterval)...) -> Segment {
    Segment(
      start: words[0].start, end: words[words.count - 1].start + 0.3,
      text: words.map(\.text).joined(), words: words.map { Word(start: $0.start, text: $0.text) })
  }
}

/// Specify what a Merge makes of the numbers, the names and the lines.
@Suite struct MergeTests {
  private let transcript = Transcript(segments: FourSpeakers.segments)

  private func labelling(names: [Int: String] = [:]) -> Labelling {
    Labelling(models: FakeSpeakers().models, turns: FourSpeakers.turns, names: names)
  }

  private func speakers(_ labelling: Labelling) -> [Speaker] {
    transcript.lines(labelledBy: labelling).speakers.map(\.speaker)
  }

  /// Merge those who have these numbers now, one after the other.
  private func merge(_ pairs: (Int, Int)..., in labelling: inout Labelling) throws {
    for (one, other) in pairs {
      let speakers = speakers(labelling)
      labelling.merge(
        try #require(speakers.first { $0.number == one }),
        with: try #require(speakers.first { $0.number == other }))
    }
  }

  private func labels(_ labelling: Labelling) -> [String] { speakers(labelling).map(\.label) }

  // MARK: - Names

  @Test(arguments: [
    (one: "דנה", other: "יואב", merged: "דנה"), ("דנה", nil, "דנה"), (nil, "יואב", "יואב"),
    (nil, nil, "דובר 2"),
  ])
  func hasTheNameOfTheLowerNumberFirst(one: String?, other: String?, merged: String) throws {
    for (first, second) in [(2, 3), (3, 2)] {
      var labelling = labelling()
      labelling.name(0, one ?? "")
      labelling.name(2, other ?? "")
      try merge((first, second), in: &labelling)
      #expect(labels(labelling) == ["דובר 1", merged, "דובר 4"])
      #expect(speakers(labelling)[1].voice == 0)
      #expect(labelling.name(of: 2) == labelling.name(of: 0))
    }
  }

  /// Guard a name that a Speaker has from an earlier Merge: it is theirs, and a third with a lower
  /// number than the one it came from does not take its place.
  @Test func keepsTheNameThatAnEarlierMergeBrought() throws {
    var labelling = labelling(names: [2: "דנה", 0: "יואב"])
    try merge((1, 3), (1, 2), in: &labelling)
    #expect(labels(labelling) == ["דנה", "דובר 4"])
    labelling.separate(2)
    #expect(labels(labelling) == ["יואב", "דנה", "דובר 4"])
  }

  /// Guard the names beneath: what is typed for a merged Speaker is gone with the Merge, and what
  /// each had is there again.
  @Test(arguments: ["תמר", ""])
  func bringsEachNameBackAfterTheMergedSpeakerWasNamed(typed: String) throws {
    let before = labelling(names: [0: "יואב", 2: "דנה"])
    for voice in [0, 2] {
      var labelling = before
      try merge((2, 3), in: &labelling)
      labelling.name(voice, typed)
      #expect(labels(labelling) == ["דובר 1", typed.isEmpty ? "דובר 2" : typed, "דובר 4"])
      labelling.separate(2)
      #expect(labelling == before)
    }
  }

  /// Guard a screen that saves what is in its field on leaving, though nothing was typed.
  @Test func isNotNamedByTheNameItHas() throws {
    var labelling = labelling(names: [2: "דנה"])
    try merge((1, 2), (1, 3), in: &labelling)
    let merged = labelling
    labelling.name(3, " דנה ")
    #expect(labelling == merged)
    labelling.separate(2)
    #expect(labels(labelling) == ["דובר 1", "דנה", "דובר 4"])
  }

  /// Guard a name given to a merged Speaker who is merged once more: it stays with those it was
  /// given to, whoever of them is separated.
  @Test(arguments: [1, 2])
  func keepsTheNameOfAMergedSpeakerThroughAnotherMerge(separated: Int) throws {
    var labelling = labelling(names: [0: "יואב"])
    try merge((3, 4), in: &labelling)
    labelling.name(2, "דנה")
    try merge((1, 3), in: &labelling)
    #expect(labels(labelling) == ["דנה", "יואב"])
    labelling.separate(separated)
    #expect(speakers(labelling).first?.name == "דנה")
    #expect(labelling.name(of: separated) == nil)
    labelling.separate(3 - separated)
    #expect(labelling == self.labelling(names: [0: "יואב"]))
  }

  /// Guard a merged Speaker whose name was cleared, and who takes that of the next.
  @Test func takesANameAfterItsOwnWasCleared() throws {
    var labelling = labelling(names: [3: "דנה", 1: "תמר"])
    try merge((1, 2), in: &labelling)
    labelling.name(3, "")
    try merge((1, 4), in: &labelling)
    #expect(labels(labelling) == ["תמר", "דובר 3"])
    labelling.separate(1)
    #expect(labels(labelling) == ["דובר 1", "דובר 3", "תמר"])
  }

  // MARK: - Three and more

  /// Guard every way of merging all four and separating them again: each who is separated has
  /// their lines, number and name back, and those who are left are one still.
  @Test func separatesInAnyOrder() throws {
    let before = labelling(names: [0: "יואב", 1: "תמר"])
    let detected = transcript.lines(labelledBy: before)
    let own = Dictionary(uniqueKeysWithValues: speakers(before).map { ($0.voice, $0) })
    let waysToMerge = [
      [(1, 2), (1, 3), (1, 4)], [(4, 3), (3, 2), (2, 1)], [(3, 4), (1, 2), (3, 1)],
    ]
    for pairs in waysToMerge {
      for order in permutations(of: [0, 1, 2, 3]) {
        var labelling = before
        for pair in pairs { try merge(pair, in: &labelling) }
        #expect(speakers(labelling).map(\.number) == [1])
        #expect(transcript.lines(labelledBy: labelling).count == 5)
        #expect(labelling.separated == before)

        for (index, voice) in order.enumerated() {
          labelling.separate(voice)
          let left = order[(index + 1)...]
          let lines = transcript.lines(labelledBy: labelling)
          for voice in order[...index] {
            #expect(
              lines.filter { $0.speaker?.voice == voice }
                == detected.filter { $0.speaker?.voice == voice })
          }
          let lead = left.compactMap { own[$0] }.min { $0.number < $1.number }
          for line in lines {
            guard let speaker = line.speaker, left.contains(speaker.voice) else { continue }
            #expect(speaker.voice == lead?.voice && speaker.number == lead?.number)
          }
        }
        #expect(labelling == before)
      }
    }
  }

  private func permutations(of voices: [Int]) -> [[Int]] {
    guard !voices.isEmpty else { return [[]] }
    return voices.flatMap { first in
      permutations(of: voices.filter { $0 != first }).map { [first] + $0 }
    }
  }

  @Test func leavesTwoWhoAreMergedAlready() throws {
    let before = labelling()
    let all = speakers(before)
    var labelling = before
    labelling.merge(all[0], with: all[1])
    let merged = labelling
    labelling.merge(all[1], with: all[0])
    labelling.separate(1)
    #expect(labelling == merged)
  }

  /// Guard what Voice Samples are chosen from.
  @Test func hasTheTurnsOfAllVoicesOfAMergedSpeaker() throws {
    var labelling = labelling()
    try merge((2, 3), in: &labelling)
    for voice in [0, 2] {
      #expect(labelling.voices(of: voice).sorted() == [0, 2])
      #expect(labelling.turns(of: voice).map(\.start) == [1, 2, 4])
    }
    #expect(labelling.turns(of: 3).map(\.start) == [0, 5])
    labelling.separate(2)
    #expect(labelling.turns(of: 0).map(\.start) == [1])
  }

  // MARK: - Who has the word

  /// Guard cross talk between the two, which is one person talking on: a third who starts during it
  /// has the word only once both have stopped.
  @Test func takesCrossTalkOfTheTwoForOnePerson() throws {
    let words = (0..<10).map { Word(start: Double($0) + 0.5, text: $0 == 0 ? "0" : " \($0)") }
    let transcript = Transcript(segments: [
      Segment(start: 0.5, end: 10, text: words.map(\.text).joined(), words: words)
    ])
    let before = Labelling(
      models: FakeSpeakers().models,
      turns: [
        SpeakerTurn(start: 0, end: 4, voice: 0), SpeakerTurn(start: 2, end: 5, voice: 1),
        SpeakerTurn(start: 4.6, end: 7, voice: 2), SpeakerTurn(start: 6, end: 10, voice: 1),
      ])
    func written(_ labelling: Labelling) -> [String] {
      transcript.lines(labelledBy: labelling).map(\.labelledText)
    }
    #expect(
      written(before) == ["דובר 1: 0 1 2 3", "דובר 2: 4", "דובר 3: 5 6", "דובר 2: 7 8 9"])
    let speakers = transcript.lines(labelledBy: before).speakers.map(\.speaker)

    var labelling = before
    labelling.merge(speakers[0], with: speakers[1])
    #expect(written(labelling) == ["דובר 1: 0 1 2 3 4", "דובר 3: 5 6", "דובר 1: 7 8 9"])
    labelling.merge(speakers[0], with: speakers[2])
    #expect(written(labelling) == ["דובר 1: 0 1 2 3 4 5 6 7 8 9"])
    labelling.separate(1)
    #expect(written(labelling) == ["דובר 1: 0 1 2 3", "דובר 2: 4", "דובר 1: 5 6", "דובר 2: 7 8 9"])
  }

  /// Guard one who answers in a word, with no pause to speak of around it, against the Merge of the
  /// two they stand between.
  @Test func leavesAShortAnswerBetweenTheTwoItsLine() throws {
    let transcript = Transcript(segments: [
      Self.segment("באת?", at: 0.3), Self.segment("כן.", at: 5.2), Self.segment("יופי.", at: 5.9),
    ])
    var labelling = Labelling(
      models: FakeSpeakers().models,
      turns: [
        SpeakerTurn(start: 0, end: 5, voice: 0), SpeakerTurn(start: 5.05, end: 5.42, voice: 1),
        SpeakerTurn(start: 5.45, end: 10, voice: 2),
      ])
    let speakers = transcript.lines(labelledBy: labelling).speakers.map(\.speaker)
    #expect(speakers.map(\.number) == [1, 2, 3])
    labelling.merge(speakers[0], with: speakers[2])
    #expect(
      transcript.lines(labelledBy: labelling).map(\.labelledText)
        == ["דובר 1: באת?", "דובר 2: כן.", "דובר 1: יופי."])
  }

  /// Guard one whose few words were heard as two voices, each for a moment only: merged, they have
  /// the word for long enough to be a line.
  @Test func hasALineOfTwoVoicesThatWereEachTooShortForOne() throws {
    let words = [(0.5, "אז"), (2, " נתחיל?"), (4.3, " כן"), (4.6, " בטח."), (5.5, " יופי.")]
      .map { Word(start: $0.0, text: $0.1) }
    let transcript = Transcript(segments: [
      Segment(start: 0.5, end: 5.5, text: words.map(\.text).joined(), words: words),
      Self.segment("רגע", at: 9.5), Self.segment("אחד", at: 11.5),
    ])
    var labelling = Labelling(
      models: FakeSpeakers().models,
      turns: [
        SpeakerTurn(start: 0, end: 4, voice: 0), SpeakerTurn(start: 4.1, end: 4.45, voice: 1),
        SpeakerTurn(start: 4.5, end: 4.85, voice: 2), SpeakerTurn(start: 4.95, end: 9, voice: 0),
        SpeakerTurn(start: 9, end: 11, voice: 1), SpeakerTurn(start: 11, end: 13, voice: 2),
      ])
    let detected = transcript.lines(labelledBy: labelling)
    #expect(detected[0].text == "אז נתחיל? כן בטח. יופי.")
    let speakers = detected.speakers.map(\.speaker)
    labelling.merge(speakers[1], with: speakers[2])
    #expect(
      transcript.lines(labelledBy: labelling).map(\.labelledText)
        == [
          "דובר 1: אז נתחיל?", "דובר 2: כן בטח.", "דובר 1: יופי.", "דובר 2: רגע", "דובר 2: אחד",
        ])
  }

  private static func segment(_ word: String, at start: TimeInterval) -> Segment {
    Segment(start: start, end: start, text: word, words: [Word(start: start, text: word)])
  }
}
