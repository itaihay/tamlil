import Foundation
import TamlilCore
import Testing

/// Specify the list of the Speakers of a Transcript, and the names a person gives them.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var detecting: TranscriptionOptions { TranscriptionOptions(detectsSpeakers: true) }

  /// Three lines of two Speakers. The one who has the first line is voice 1.
  private var heard: [Segment] {
    [("בוקר טוב", 0.1), ("מה שלומך היום?", 1.1), ("הכול בסדר גמור", 2.1)].map { text, start in
      Segment(
        start: start, end: start + 0.8, text: text, words: [Word(start: start, text: text)])
    }
  }

  private var turns: [SpeakerTurn] {
    [
      SpeakerTurn(start: 0, end: 1, voice: 1), SpeakerTurn(start: 1, end: 2, voice: 0),
      SpeakerTurn(start: 2, end: 3, voice: 1),
    ]
  }

  private var unnamed: String {
    "דובר 1: בוקר טוב\nדובר 2: מה שלומך היום?\nדובר 1: הכול בסדר גמור"
  }

  /// What is copied of the Recording `id` with its Speakers shown.
  private func text(of id: UUID, in keeper: any RecordingKeeper) -> String? {
    keeper.transcript(of: id)?.lines(labelledBy: keeper.labelling(of: id))
      .text(includingTimestamps: false)
  }

  /// Name a Speaker as the page does, which has read the Labelling before.
  private func name(
    _ voice: Int, _ name: String, of id: UUID, in keeper: any RecordingKeeper
  ) throws {
    let labelling = try #require(keeper.labelling(of: id))
    let named = try keeper.nameSpeaker(voice, as: name, in: labelling, of: id)
    #expect(named != nil)
    #expect(named == keeper.labelling(of: id))
  }

  /// Open a Library with one Entry whose Speakers were detected.
  private func openLabelled(
    speakers: FakeSpeakers? = nil
  ) async throws -> (library: Library<FakeRecognizer>, id: Entry.ID) {
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: heard), speakers: speakers ?? FakeSpeakers(hearing: turns))
    let addition = await library.add(try recording("meeting", seconds: 3), options: detecting)
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    try await wait { !library.isUnderway }
    #expect(text(of: entry.id, in: library) == unnamed)
    return (library, entry.id)
  }

  /// Where the one Labelling of the Entry `id` is saved.
  private func labellingFile(of id: Entry.ID) throws -> URL {
    let labellings = root.appending(path: "Library/Entries/\(id.uuidString)/Labellings")
    let files = FileManager.default.enumerator(at: labellings, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }
    return try #require(files?.first { $0.pathExtension == "json" })
  }

  // MARK: - Names

  /// Guard the whole path: every line of the Speaker has the name, and what was detected and the
  /// text stay as they were, also after a restart.
  @Test func namesASpeakerOnAllOfTheirLines() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    let detected = try #require(library.labelling(of: id))
    try name(1, "דנה", of: id, in: library)

    for library in [library, openLibrary()] {
      #expect(
        text(of: id, in: library)
          == "דנה: בוקר טוב\nדובר 2: מה שלומך היום?\nדנה: הכול בסדר גמור")
      let labelling = try #require(library.labelling(of: id))
      #expect(labelling.names == [1: "דנה"])
      #expect(labelling.isSameDetection(as: detected))
      let transcript = try #require(library.transcript(of: id))
      #expect(transcript == Transcript(segments: heard))
      #expect(
        transcript.lines(labelledBy: labelling)[0].written(includingTimestamp: true)
          == "[0:00] דנה: בוקר טוב")
    }
  }

  @Test(arguments: ["", " \n "])
  func bringsTheNumberBackWhenANameIsCleared(typed: String) async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(0, "יואב", of: id, in: library)
    #expect(text(of: id, in: library)?.contains("יואב: מה שלומך היום?") == true)
    try name(0, typed, of: id, in: library)

    for library in [library, openLibrary()] {
      #expect(text(of: id, in: library) == unnamed)
      #expect(library.labelling(of: id)?.names == [:])
    }
  }

  @Test func keepsTwoSpeakersOfTheSameNameApart() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(0, "דנה", of: id, in: library)
    try name(1, "דנה", of: id, in: library)

    for library in [library, openLibrary()] {
      #expect(
        text(of: id, in: library)
          == "דנה: בוקר טוב\nדנה: מה שלומך היום?\nדנה: הכול בסדר גמור")
      let speakers = try #require(library.transcript(of: id))
        .lines(labelledBy: library.labelling(of: id)).speakers
      #expect(speakers.map(\.speaker.numberLabel) == ["דובר 1", "דובר 2"])
      #expect(speakers.map(\.speaker.label) == ["דנה", "דנה"])
    }
    try name(1, "", of: id, in: library)
    #expect(
      text(of: id, in: library)
        == "דובר 1: בוקר טוב\nדנה: מה שלומך היום?\nדובר 1: הכול בסדר גמור")
  }

  /// Guard the lines of what is copied against a name that is pasted with line breaks.
  @Test(arguments: [
    "  דנה כהן ", "דנה\nכהן", "\nדנה\r\n\r\nכהן\n", "דנה\u{2028}כהן", "דנה\t כהן\u{2029}",
  ])
  func makesOneLineOfAName(typed: String) async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(0, typed, of: id, in: library)
    #expect(
      text(of: id, in: library)
        == "דובר 1: בוקר טוב\nדנה כהן: מה שלומך היום?\nדובר 1: הכול בסדר גמור")
  }

  /// Guard names given before the labels were hidden, and given while they are.
  @Test func keepsNamesWhileTheLabelsAreHidden() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(1, "דנה", of: id, in: library)
    library.includeSpeakers(false, in: id)
    try name(0, "יואב", of: id, in: library)
    #expect(!library.entries[0].options.includesSpeakers)

    let reopened = openLibrary()
    reopened.includeSpeakers(true, in: id)
    #expect(
      text(of: id, in: reopened)
        == "דנה: בוקר טוב\nיואב: מה שלומך היום?\nדנה: הכול בסדר גמור")
  }

  /// Guard a full phone: the person is told, and everybody is called what they were.
  @Test func changesNothingWhenANameCannotBeSaved() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(1, "דנה", of: id, in: library)
    let labelling = try #require(library.labelling(of: id))

    // Where it is saved stands something that no file can take the place of, and it is read from
    // beside that.
    let file = try labellingFile(of: id)
    try FileManager.default.moveItem(
      at: file, to: file.deletingLastPathComponent().appending(path: "moved.json"))
    try FileManager.default.createDirectory(
      at: file.appending(path: "taken"), withIntermediateDirectories: true)
    #expect(library.labelling(of: id) == labelling)
    #expect(throws: (any Error).self) {
      try library.nameSpeaker(0, as: "יואב", in: labelling, of: id)
    }
    #expect(library.labelling(of: id) == labelling)
  }

  // MARK: - What a name belongs to

  /// Guard the names of one Transcript against another Recording's, and those of what one pair of
  /// models heard against another pair's.
  @Test func namesBelongToOneLabelling() async throws {
    defer { removeRoot() }
    let first = FakeSpeakers(hearing: turns)
    let (library, id) = try await openLabelled(speakers: first)
    let addition = await library.add(
      try recording("other", level: 0.2, seconds: 3), options: detecting)
    guard case .added(let other) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      return
    }
    try await wait { !library.isUnderway }
    try name(1, "דנה", of: id, in: library)
    #expect(text(of: other.id, in: library) == unnamed)

    try await detectAgain(id, with: FakeSpeakers(hearing: turns, models: "2")) {
      #expect(self.text(of: id, in: $0) == self.unnamed)
    }
    #expect(openLibrary(speakers: first).labelling(of: id)?.names == [1: "דנה"])
  }

  /// Guard names against Speakers that are detected again although they have been, and against a
  /// voice that is somebody else the next time.
  @Test(arguments: [true, false])
  func keepsNamesOnlyIfTheSameIsHeardAgain(hearingTheSame isSame: Bool) async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(1, "דנה", of: id, in: library)
    let shown = try #require(library.labelling(of: id))

    let swapped = turns.map { SpeakerTurn(start: $0.start, end: $0.end, voice: 1 - $0.voice) }
    try await detectAgain(id, with: FakeSpeakers(hearing: isSame ? turns : swapped)) { library in
      #expect(library.labelling(of: id)?.names == (isSame ? [1: "דנה"] : [:]))
      // A page that still shows what was heard before.
      let named = try library.nameSpeaker(0, as: "יואב", in: shown, of: id)
      #expect((named != nil) == isSame)
      #expect(library.labelling(of: id)?.names == (isSame ? [0: "יואב", 1: "דנה"] : [:]))
    }
  }

  /// Have the Speakers of the Entry `id`, which has a Labelling, detected once more by `speakers`
  /// in an app that believes that it was interrupted.
  private func detectAgain(
    _ id: Entry.ID, with speakers: FakeSpeakers,
    _ check: (Library<FakeRecognizer>) throws -> Void
  ) async throws {
    let details = root.appending(path: "Library/Entries/\(id.uuidString)/details.json")
    let interrupted = try String(contentsOf: details, encoding: .utf8)
      .replacing(#""speakers":"done""#, with: #""speakers":"interrupted""#)
    try Data(interrupted.utf8).write(to: details)
    let library = openLibrary(speakers: speakers)
    #expect(try entry(id, in: library).speakers == .interrupted)
    library.detectSpeakers(of: id)
    try await wait { !library.isUnderway }
    #expect(speakers.searches.count == 1)
    #expect(try entry(id, in: library).speakers == .done)
    try check(library)
  }

  /// Guard what was detected by the version before there were names.
  @Test func readsALabellingFromBeforeThereWereNames() async throws {
    defer { removeRoot() }
    let (closed, id) = try await openLabelled()
    let file = try labellingFile(of: id)
    let old = try String(contentsOf: file, encoding: .utf8)
      .replacing(#""formatVersion":3"#, with: #""formatVersion":1"#)
      .replacing(#/"(names|merges)":({}|\[\]),?/#, with: "")
      .replacing(",}", with: "}")
    #expect(!old.contains("names") && !old.contains("merges"))
    #expect(old.contains(#""formatVersion":1"#))
    try Data(old.utf8).write(to: file)
    #expect(!closed.isUnderway)

    let library = openLibrary()
    #expect(text(of: id, in: library) == unnamed)
    try name(1, "דנה", of: id, in: library)
    #expect(openLibrary().labelling(of: id)?.names == [1: "דנה"])
  }

  // MARK: - Recordings that are shared

  /// Guard the names on their way into the Library, where they can go on being changed.
  @Test func savesTheNamesOfASharedRecording() async throws {
    defer { removeRoot() }
    let speakers = FakeSpeakers(hearing: turns)
    let library = openLibrary(hearing: FakeRecognizer(hearing: heard), speakers: speakers)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("meeting", seconds: 3), to: unsaved, options: detecting).id
    try await wait { isIdle(library, unsaved) }
    try name(1, "דנה", of: id, in: unsaved)
    let named = "דנה: בוקר טוב\nדובר 2: מה שלומך היום?\nדנה: הכול בסדר גמור"
    #expect(text(of: id, in: unsaved) == named)
    let reopened = openUnsaved(beside: library)
    #expect(text(of: id, in: reopened) == named)

    _ = try await save(id, of: reopened)
    for library in [library, openLibrary()] { #expect(text(of: id, in: library) == named) }
    try name(1, "", of: id, in: library)
    #expect(text(of: id, in: openLibrary()) == unnamed)
    #expect(speakers.searches.count == 1)
  }

  @Test func forgetsTheNamesOfASharedRecordingThatIsDismissed() async throws {
    defer { removeRoot() }
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: heard), speakers: FakeSpeakers(hearing: turns))
    let unsaved = openUnsaved(beside: library)
    let file = try recording("meeting", seconds: 3)
    let id = try await share(file, to: unsaved, options: detecting).id
    try await wait { isIdle(library, unsaved) }
    try name(1, "דנה", of: id, in: unsaved)
    try unsaved.dismiss(id)

    #expect(try unsavedFiles().isEmpty)
    let again = try await share(
      recording("meeting", seconds: 3), to: unsaved, options: detecting
    ).id
    try await wait { isIdle(library, unsaved) }
    #expect(text(of: again, in: unsaved) == unnamed)
  }
}

/// Specify who is in the list of Speakers, and with which words.
@Suite struct ListedSpeakersTests {
  private func speaker(_ number: Int, _ name: String? = nil) -> Speaker {
    Speaker(voice: 10 - number, number: number, name: name)
  }

  @Test func listsEverySpeakerByNumberWithTheirLongestLine() {
    let lines = [
      SpokenLine(start: 0, speaker: speaker(1, "תמר"), text: "כן"),
      SpokenLine(start: 1, speaker: speaker(2, "אבי"), text: "בטח"),
      SpokenLine(start: 2, speaker: speaker(1, "תמר"), text: "אז בוא נתחיל"),
      SpokenLine(start: 3, speaker: speaker(3), text: "רגע"),
      SpokenLine(start: 4, speaker: speaker(2, "אבי"), text: "טוב"),
    ]
    #expect(lines.speakers.map(\.speaker) == [speaker(1, "תמר"), speaker(2, "אבי"), speaker(3)])
    // Of two lines as long as each other, the first.
    #expect(lines.speakers.map(\.sample) == ["אז בוא נתחיל", "בטח", "רגע"])
    #expect(lines.speakers.map(\.id) == [9, 8, 7])
  }

  /// Guard one who is heard only while another goes on, and has no line and so no number.
  @Test func leavesOutWhoIsHeardOnlyInCrossTalk() {
    let labelling = Labelling(
      models: FakeSpeakers().models,
      turns: [
        SpeakerTurn(start: 0, end: 10, voice: 0), SpeakerTurn(start: 3, end: 4, voice: 1),
        SpeakerTurn(start: 11, end: 14, voice: 2),
      ], names: [1: "דנה"])
    let lines = Transcript(segments: [
      Segment(start: 0, end: 10, text: "אני מדבר"),
      Segment(start: 11, end: 14, text: "ואני אחריו"),
    ]).lines(labelledBy: labelling)
    #expect(lines.speakers.map(\.speaker.label) == ["דובר 1", "דובר 2"])
    #expect(lines.speakers.map(\.id) == [0, 2])
  }

  @Test func listsNobodyWithoutLabels() {
    #expect([SpokenLine(start: 0, text: "כן")].speakers.isEmpty)
  }

  /// Guard a search that is on when a Speaker is named: it stays at its Match, and the name, which
  /// nobody said, is not found.
  @Test func leavesAnOpenSearchWhereItIsWhenASpeakerIsNamed() {
    let texts = ["דנה כאן", "שלום דנה"]
    func lines(_ name: String?) -> [SpokenLine] {
      texts.enumerated().map { index, text in
        SpokenLine(start: Double(index), speaker: speaker(1, name), text: text)
      }
    }
    var search = TranscriptSearch(lines(nil), typed: "דנה")
    search.move(by: 1)
    search.search(in: lines("דנה"))
    #expect(search.summary == "2 of 2")
    #expect(search.currentStart?.line == 1)
    #expect(search.highlights(in: lines("דנה")[1], at: 1).current == 0)
  }
}
