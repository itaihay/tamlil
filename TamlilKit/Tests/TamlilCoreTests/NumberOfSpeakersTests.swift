import Foundation
import Testing

@testable import TamlilCore

/// Specify the number of Speakers that a person chooses for a Recording whose Speakers were
/// detected.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var detecting: TranscriptionOptions { TranscriptionOptions(detectsSpeakers: true) }

  /// What is copied of the Recording `id` with its Speakers shown.
  private func text(of id: UUID, in keeper: any RecordingKeeper) -> String? {
    keeper.transcript(of: id)?.lines(labelledBy: keeper.labelling(of: id))
      .text(includingTimestamps: false)
  }

  /// Who is heard in each line of the Recording `id`, by what they are called without "דובר".
  private func labels(of id: UUID, in keeper: any RecordingKeeper) -> [String] {
    keeper.transcript(of: id)?.lines(labelledBy: keeper.labelling(of: id))
      .compactMap { $0.speaker?.label.replacing("דובר ", with: "") } ?? []
  }

  private func speakers(of id: UUID, in keeper: any RecordingKeeper) -> [ListedSpeaker] {
    guard let labelling = keeper.labelling(of: id) else { return [] }
    return keeper.transcript(of: id)?.speakers(labelledBy: labelling) ?? []
  }

  /// Choose a number as the page does, which has read the Labelling before.
  private func choose(
    _ limit: Int?, of id: UUID, in keeper: any RecordingKeeper
  ) throws {
    let labelling = try #require(keeper.labelling(of: id))
    let changed = try keeper.limitSpeakers(to: limit, in: labelling, of: id)
    #expect(changed?.speakerLimit == limit)
    #expect(changed == keeper.labelling(of: id))
  }

  /// Give a `name` to whoever has this number.
  private func name(
    _ number: Int, _ name: String, of id: UUID, in keeper: any RecordingKeeper
  ) throws {
    let labelling = try #require(keeper.labelling(of: id))
    let speaker = try #require(
      speakers(of: id, in: keeper).first { $0.speaker.number == number })
    #expect(try keeper.nameSpeaker(speaker.id, as: name, in: labelling, of: id) != nil)
  }

  private func merge(
    _ one: Int, _ other: Int, of id: UUID, in keeper: any RecordingKeeper
  ) throws {
    let labelling = try #require(keeper.labelling(of: id))
    let speakers = speakers(of: id, in: keeper).map(\.speaker)
    let merged = try keeper.mergeSpeakers(
      #require(speakers.first { $0.number == one }),
      #require(speakers.first { $0.number == other }), in: labelling, of: id)
    #expect(merged != nil && merged != labelling)
  }

  private func openMeeting(
    speakers: FakeSpeakers = Meeting.speakers()
  ) -> Library<FakeRecognizer> {
    openLibrary(
      hearing: FakeRecognizer(hearing: Meeting.segments), speakers: speakers, stretchLength: 10)
  }

  /// Open a Library with one Entry, a meeting of three people who are taken for six.
  private func openLabelled(
    speakers: FakeSpeakers = Meeting.speakers()
  ) async throws -> (library: Library<FakeRecognizer>, id: Entry.ID) {
    let library = openMeeting(speakers: speakers)
    let addition = await library.add(try recording("meeting", seconds: 30), options: detecting)
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    try await wait { !library.isUnderway }
    return (library, entry.id)
  }

  /// Where the one Labelling of the Entry `id` is saved.
  private func labellingFile(of id: Entry.ID) throws -> URL {
    let labellings = root.appending(path: "Library/Entries/\(id.uuidString)/Labellings")
    let files = FileManager.default.enumerator(at: labellings, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }
    return try #require(files?.first { $0.pathExtension == "json" })
  }

  // MARK: - Who says what

  /// Guard the whole path: three people taken for six are three again, in the lines, in what is
  /// copied and in a search, without the audio being searched again, also after a restart.
  /// Automatic brings the six back.
  @Test func joinsTheSpeakersToTheNumberThatIsChosen() async throws {
    defer { removeRoot() }
    let engine = Meeting.speakers()
    let (library, id) = try await openLabelled(speakers: engine)
    #expect(labels(of: id, in: library) == ["1", "2", "3", "4", "5", "6"])
    let detected = try #require(library.labelling(of: id))
    #expect(detected.canLimitSpeakers && detected.speakerLimit == nil)

    try choose(3, of: id, in: library)
    for library in [library, openLibrary()] {
      #expect(
        text(of: id, in: library) == """
          דובר 1: בוקר טוב
          דובר 2: שלום לכולם
          דובר 3: אפשר להתחיל?
          דובר 1: כן בטח
          דובר 2: רגע אחד
          דובר 3: אני מחכה
          """)
      let labelling = try #require(library.labelling(of: id))
      #expect(labelling.speakerLimit == 3)
      #expect(!labelling.isSameDetection(as: detected))
      let lines = try #require(library.transcript(of: id)).lines(labelledBy: labelling)
      #expect(TranscriptSearch(lines, typed: "אני מחכה").currentStart?.line == 5)
      #expect(library.transcript(of: id) == Transcript(segments: Meeting.segments))
    }
    for (limit, expected) in [
      (4, ["1", "2", "3", "1", "2", "4"]), (5, ["1", "2", "3", "1", "4", "5"]),
      (6, ["1", "2", "3", "4", "5", "6"]), (10, ["1", "2", "3", "4", "5", "6"]),
    ] {
      try choose(limit, of: id, in: library)
      #expect(labels(of: id, in: library) == expected)
    }
    try choose(2, of: id, in: library)
    #expect(Set(labels(of: id, in: library)) == ["1", "2"])

    try choose(nil, of: id, in: library)
    for library in [library, openLibrary()] { #expect(library.labelling(of: id) == detected) }
    #expect(engine.searches.count == 3)
  }

  /// Guard those who are there: nobody is split to make up the number, and the list says why there
  /// are not more.
  @Test(arguments: [3, 5, 10])
  func splitsNobodyWhereFewerWereHeard(limit: Int) async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled(speakers: Meeting.speakers(alike: true))
    let before = text(of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "2", "3", "1", "2", "3"])
    try choose(limit, of: id, in: library)
    for library in [library, openLibrary()] {
      #expect(text(of: id, in: library) == before)
      #expect(
        fewerSpeakersText(speakers(of: id, in: library).count, limit: limit)
          == (limit == 3 ? nil : "Only 3 speakers were heard."))
    }
  }

  /// Guard a short Recording, which is searched as a whole, where the engine heard them all apart.
  @Test func joinsSpeakersOfARecordingOfOneStretch() async throws {
    defer { removeRoot() }
    let engine = FakeSpeakers(inStretches: [Meeting.wholeStretch])
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: Meeting.segments), speakers: engine, stretchLength: 60)
    let addition = await library.add(try recording("memo", seconds: 30), options: detecting)
    guard case .added(let entry) = addition else { throw CancellationError() }
    try await wait { !library.isUnderway }
    #expect(labels(of: entry.id, in: library) == ["1", "2", "3", "4", "5", "6"])
    try choose(3, of: entry.id, in: library)
    #expect(labels(of: entry.id, in: library) == ["1", "2", "3", "1", "2", "3"])
    #expect(engine.stretchLengths == [30])
  }

  // MARK: - Names

  /// Guard the names against being typed again: each goes with the person, and where two meet it is
  /// that of the one who talks more, whoever comes first.
  @Test func takesTheNamesAlong() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    // Speaker 4 talks more than 1, and 2 more than 5.
    try name(1, "דנה", of: id, in: library)
    try name(4, "תמר", of: id, in: library)
    try name(2, "יואב", of: id, in: library)
    try name(5, "אבי", of: id, in: library)
    let named = try #require(library.labelling(of: id))

    try choose(3, of: id, in: library)
    for library in [library, openLibrary()] {
      #expect(labels(of: id, in: library) == ["תמר", "יואב", "3", "תמר", "יואב", "3"])
    }
    try choose(5, of: id, in: library)
    #expect(labels(of: id, in: library) == ["תמר", "יואב", "3", "תמר", "4", "5"])
    try choose(nil, of: id, in: openLibrary())
    for library in [library, openLibrary()] { #expect(library.labelling(of: id) == named) }
  }

  /// Guard the name of a merged Speaker, which counts with all that they say.
  @Test func takesTheNameOfAMergedSpeakerAlongOnce() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(3, "דנה", of: id, in: library)
    try name(4, "תמר", of: id, in: library)
    try merge(1, 3, of: id, in: library)
    try merge(1, 6, of: id, in: library)
    #expect(labels(of: id, in: library) == ["דנה", "2", "דנה", "תמר", "5", "דנה"])
    try choose(3, of: id, in: library)
    #expect(labels(of: id, in: library) == ["תמר", "2", "דנה", "תמר", "2", "דנה"])
  }

  /// Guard a name that was given while a number was chosen: Automatic has it too from then on, for
  /// the one who says most of that, unless they have a name.
  @Test func bringsANameThatWasGivenSinceToAutomatic() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(4, "תמר", of: id, in: library)
    try choose(3, of: id, in: library)
    #expect(labels(of: id, in: library) == ["תמר", "2", "3", "תמר", "2", "3"])
    // Instead of a name that Automatic has, and for one who has none there.
    try name(1, "מיכל", of: id, in: openLibrary())
    try name(3, "דנה", of: id, in: openLibrary())
    // It is still one that was given since after another change of the number.
    try choose(4, of: id, in: openLibrary())
    #expect(labels(of: id, in: library) == ["מיכל", "2", "3", "מיכל", "2", "דנה"])

    let expected = ["1", "2", "3", "תמר", "5", "דנה"]
    try choose(nil, of: id, in: openLibrary())
    #expect(labels(of: id, in: library) == expected)
    try choose(2, of: id, in: library)
    try choose(nil, of: id, in: library)
    #expect(labels(of: id, in: library) == expected)
  }

  /// Guard a name that Automatic has already against a second Speaker there, however the name went
  /// from number to number.
  @Test func givesNobodyOnAutomaticANameThatOnlyFollowed() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    // The other half of this person talks more.
    try name(1, "דנה", of: id, in: library)
    for limit in [3, 2, 5, nil] { try choose(limit, of: id, in: library) }
    #expect(labels(of: id, in: library) == ["דנה", "2", "3", "4", "5", "6"])
  }

  @Test func takesNoNameToAutomaticThatWasClearedAgain() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try name(1, "דנה", of: id, in: library)
    try choose(3, of: id, in: library)
    try name(1, "", of: id, in: library)
    try name(2, "יואב", of: id, in: library)
    try name(2, "", of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "2", "3", "1", "2", "3"])
    try choose(nil, of: id, in: library)
    #expect(labels(of: id, in: library) == ["דנה", "2", "3", "4", "5", "6"])
  }

  // MARK: - Merges

  /// Guard both kinds: a Merge made on a number is gone with it, and one of Automatic comes back
  /// with that, with the name it was given.
  @Test func bringsBackOnlyTheMergesOfAutomatic() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try merge(2, 5, of: id, in: library)
    try name(2, "יואב", of: id, in: library)
    let merged = try #require(library.labelling(of: id))

    try choose(3, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "יואב", "3", "1", "יואב", "3"])
    #expect(library.labelling(of: id)?.merges == [])
    try merge(1, 3, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "יואב", "1", "1", "יואב", "1"])

    let four = ["1", "יואב", "3", "1", "יואב", "4"]
    try choose(4, of: id, in: library)
    #expect(labels(of: id, in: library) == four)
    try choose(6, of: id, in: library)
    #expect(library.labelling(of: id)?.merges == [])
    try choose(nil, of: id, in: library)
    for library in [library, openLibrary()] { #expect(library.labelling(of: id) == merged) }
  }

  /// Guard a name that comes to a Speaker who is merged on Automatic: it is theirs on all lines.
  @Test func givesAMergedSpeakerOfAutomaticANameThatWasGivenSince() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try merge(3, 6, of: id, in: library)
    try choose(3, of: id, in: library)
    try merge(2, 3, of: id, in: library)
    try name(2, "דנה", of: id, in: library)
    try choose(nil, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "2", "דנה", "4", "5", "דנה"])
  }

  /// Guard what else can be done with Speakers, which is no different with a number.
  @Test func namesMergesAndSeparatesAfterANumberIsChosen() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    try choose(3, of: id, in: library)
    try name(1, "תמר", of: id, in: library)
    try merge(2, 3, of: id, in: library)
    #expect(labels(of: id, in: library) == ["תמר", "2", "2", "תמר", "2", "2"])
    let listed = speakers(of: id, in: library)
    #expect(listed.map { $0.voiceSamples.isEmpty } == [false, false])
    // Each from their own lines.
    #expect(Set(listed[0].voiceSamples.map(\.text)).isSubset(of: ["בוקר טוב", "כן בטח"]))
    let labelling = try #require(library.labelling(of: id))
    #expect(try library.separateSpeaker(2, in: labelling, of: id) != nil)
    for library in [library, openLibrary()] {
      #expect(labels(of: id, in: library) == ["תמר", "2", "3", "תמר", "2", "3"])
    }
  }

  // MARK: - What it belongs to

  /// Guard a list that still shows the Speakers of before: a voice of those may be somebody else.
  @Test func changesNothingForAListOfTheSpeakersBefore() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    let shown = try #require(library.labelling(of: id))
    try choose(3, of: id, in: library)
    let chosen = try #require(library.labelling(of: id))
    #expect(try library.nameSpeaker(3, as: "דנה", in: shown, of: id) == nil)
    #expect(try library.limitSpeakers(to: 4, in: shown, of: id) == nil)
    #expect(library.labelling(of: id) == chosen)
  }

  /// Guard a full phone: the person is told, and everybody is who they were.
  @Test func changesNothingWhenTheNumberCannotBeSaved() async throws {
    defer { removeRoot() }
    let (library, id) = try await openLabelled()
    let labelling = try #require(library.labelling(of: id))
    // As for a name, in `NamingSpeakersTests.swift`.
    let file = try labellingFile(of: id)
    try FileManager.default.moveItem(
      at: file, to: file.deletingLastPathComponent().appending(path: "moved.json"))
    try FileManager.default.createDirectory(
      at: file.appending(path: "taken"), withIntermediateDirectories: true)
    #expect(throws: (any Error).self) {
      try library.limitSpeakers(to: 3, in: labelling, of: id)
    }
    #expect(library.labelling(of: id) == labelling)
  }

  /// Guard what the person chose against Speakers that are detected again although they have been.
  @Test func keepsTheNumberIfTheSameIsHeardAgain() async throws {
    defer { removeRoot() }
    let (closed, id) = try await openLabelled()
    try name(2, "יואב", of: id, in: closed)
    try choose(3, of: id, in: closed)
    let chosen = closed.labelling(of: id)
    let library = try await detectAgain(id)
    #expect(library.labelling(of: id) == chosen)
  }

  /// Guard the names of one from before each voice was saved: they stay when the same is heard
  /// again, and the number can be chosen from then on.
  @Test func canHaveANumberOnceTheSameIsHeardAgain() async throws {
    defer { removeRoot() }
    let (closed, id) = try await openLabelled()
    try name(2, "יואב", of: id, in: closed)
    try rewriteLabelling(in: labellingFile(of: id), asFormat: 3, without: ["stretches"])
    #expect(openLibrary().labelling(of: id)?.canLimitSpeakers == false)
    let library = try await detectAgain(id)
    try choose(3, of: id, in: library)
    #expect(labels(of: id, in: library) == ["1", "יואב", "3", "1", "יואב", "3"])
  }

  /// Have the Speakers of the Entry `id`, which has a Labelling, detected once more in an app that
  /// believes that it was interrupted.
  private func detectAgain(_ id: Entry.ID) async throws -> Library<FakeRecognizer> {
    let details = root.appending(path: "Library/Entries/\(id.uuidString)/details.json")
    let interrupted = try String(contentsOf: details, encoding: .utf8)
      .replacing(#""speakers":"done""#, with: #""speakers":"interrupted""#)
    try Data(interrupted.utf8).write(to: details)
    let engine = Meeting.speakers()
    let library = openMeeting(speakers: engine)
    library.detectSpeakers(of: id)
    try await wait { !library.isUnderway }
    #expect(engine.searches.count == 3)
    return library
  }

  /// Guard what was saved before there was a number to choose: it is shown as it was, it can be
  /// named, and it has no number.
  @Test func readsALabellingFromBeforeTheVoicesWereSaved() async throws {
    defer { removeRoot() }
    let (_, id) = try await openLabelled()
    let old = """
      {"formatVersion":3,
      "transcriptModel":{"repository":"owner/model","commit":"1","variant":"int8"},
      "segmentationModel":{"repository":"owner/turns","commit":"1","variant":"int8"},
      "embeddingModel":{"repository":"owner/voices","commit":"1","variant":"resnet"},
      "turns":[{"start":0,"end":4,"voice":1},{"start":4,"end":14,"voice":0},
      {"start":14,"end":30,"voice":2}],
      "names":{"1":"דנה","2":"אבי"},"merges":[{"voices":[1,2],"names":{"1":"תמר","2":"תמר"}}]}
      """
    try Data(old.utf8).write(to: labellingFile(of: id))

    let library = openLibrary()
    #expect(labels(of: id, in: library) == ["תמר", "2", "2", "תמר", "תמר", "תמר"])
    let labelling = try #require(library.labelling(of: id))
    #expect(!labelling.canLimitSpeakers && labelling.speakerLimit == nil)
    #expect(try library.limitSpeakers(to: 2, in: labelling, of: id) == labelling)
    #expect(try library.separateSpeaker(1, in: labelling, of: id) != nil)
    try name(2, "יואב", of: id, in: library)
    #expect(labels(of: id, in: openLibrary()) == ["דנה", "יואב", "יואב", "אבי", "אבי", "אבי"])
  }

  // MARK: - Other Transcripts and shared Recordings

  /// Guard a second Transcript: the number holds for both, and either can go back to Automatic.
  @Test func takesTheNumberToAnotherTranscript() async throws {
    defer { removeRoot() }
    let current = modelID("1")
    let engine = Meeting.speakers()
    let library = Library(
      directory: root.appending(path: "Library"),
      line: Line(
        scheduler: scheduler, speakers: engine, stretchLength: 10, model: { current }
      ) { _ in Transcriber(recognizer: FakeRecognizer(hearing: Meeting.segments)) })
    let addition = await library.add(try recording("meeting", seconds: 30), options: detecting)
    guard case .added(let entry) = addition else { throw CancellationError() }
    let id = entry.id
    try await wait { !library.isUnderway }
    try name(2, "יואב", of: id, in: library)
    try choose(3, of: id, in: library)
    try name(3, "דנה", of: id, in: library)

    library.transcribe(id, with: modelID("2"))
    try await wait { try! self.entry(id, in: library).anotherTranscription.isUnderway == false }
    #expect(library.versions(of: id).count == 2)
    #expect(library.labelling(of: id)?.speakerLimit == 3)
    #expect(labels(of: id, in: library) == ["1", "יואב", "דנה", "1", "יואב", "דנה"])
    try choose(4, of: id, in: library)

    library.show(modelID("1"), in: id)
    #expect(labels(of: id, in: library) == ["1", "יואב", "3", "1", "יואב", "דנה"])
    try choose(nil, of: id, in: library)
    library.show(modelID("2"), in: id)
    #expect(labels(of: id, in: library) == ["1", "יואב", "3", "4", "5", "דנה"])
    #expect(engine.searches.count == 3)
  }

  /// Guard the number on its way into the Library, where another can still be chosen.
  @Test func savesTheNumberOfASharedRecording() async throws {
    defer { removeRoot() }
    let library = openMeeting()
    let unsaved = openUnsaved(beside: library)
    let id = try await share(
      recording("meeting", seconds: 30), to: unsaved, options: detecting
    ).id
    try await wait { isIdle(library, unsaved) }
    try name(2, "יואב", of: id, in: unsaved)
    try choose(3, of: id, in: unsaved)
    let reopened = openUnsaved(beside: library)
    let three = ["1", "יואב", "3", "1", "יואב", "3"]
    for keeper in [unsaved, reopened] { #expect(labels(of: id, in: keeper) == three) }

    _ = try await save(id, of: reopened)
    for library in [library, openLibrary()] {
      #expect(library.labelling(of: id)?.speakerLimit == 3)
      #expect(labels(of: id, in: library) == three)
    }
    try choose(4, of: id, in: library)
    try choose(nil, of: id, in: library)
    #expect(labels(of: id, in: openLibrary()) == ["1", "יואב", "3", "4", "5", "6"])
  }

  /// Guard the voices, by which a person could be told from others: they are in one file, beside
  /// the audio, and in nothing that leaves the Entry.
  @Test func givesTheVoicesToNobody() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let library = Library(
      directory: root.appending(path: "Library"),
      line: Line(
        scheduler: scheduler, speakers: Meeting.speakers(), stretchLength: 10,
        model: modelID("1")
      ) { Transcriber(recognizer: FakeRecognizer(hearing: Meeting.segments)) },
      writer: { writer })
    let addition = await library.add(try recording("meeting", seconds: 30), options: detecting)
    guard case .added(let entry) = addition else { throw CancellationError() }
    try await wait { !library.isUnderway }
    try choose(3, of: entry.id, in: library)
    library.summarize(entry.id, description: nil)
    try await wait { !library.entries[0].summaryStage.isUnderway && library.entries[0].hasSummary }

    let said = """
      דובר 1: בוקר טוב
      דובר 2: שלום לכולם
      דובר 3: אפשר להתחיל?
      דובר 1: כן בטח
      דובר 2: רגע אחד
      דובר 3: אני מחכה
      """
    // Copy and Share give the text, an export the file, and a Summary is made from the request.
    #expect(text(of: entry.id, in: library) == said)
    let exported = TranscriptFile(recordingName: "meeting", text: said).contents
    #expect(String(decoding: exported, as: UTF8.self) == "\u{FEFF}\(said)")
    #expect(writer.requests.map(\.text) == [said])

    // The first voice, whose first number is 1.
    let voice = Data([0, 0, 0x80, 0x3F, 0, 0, 0, 0]).base64EncodedString().prefix(10)
    let folder = root.appending(path: "Library/Entries/\(entry.id.uuidString)")
    let holding = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { file in
        (try? String(contentsOf: file, encoding: .utf8))?.contains(voice) == true
      }
    let file = try labellingFile(of: entry.id)
    #expect(holding?.map(\.lastPathComponent) == [file.lastPathComponent])
  }
}

/// Hold a meeting of three people in three Stretches of 10 seconds. Each of them has two of the
/// six lines, and sounds different in the second.
enum Meeting {
  /// When each line starts and ends. Of the first person the second is longer, of the second the
  /// first, and of the third the second.
  private static let times: [(start: TimeInterval, end: TimeInterval)] = [
    (0, 4), (4, 10), (10, 14), (14, 20), (20, 23.5), (23.5, 30),
  ]

  static let segments = zip(
    times, ["בוקר טוב", "שלום לכולם", "אפשר להתחיל?", "כן בטח", "רגע אחד", "אני מחכה"]
  ).map { time, text in
    Segment(
      start: time.start + 0.1, end: time.end - 0.1, text: text,
      words: [Word(start: time.start + 0.1, text: text)])
  }

  /// What is heard in each line. The second of a person is too far from the first to be taken for
  /// the same without being told, though nobody else is as close: the first person is the closest
  /// to themselves, and the third the farthest.
  private static func voices(alike: Bool) -> [[Float]] {
    let own: [Float] = alike ? [1, 1, 1] : [0.58, 0.54, 0.5]
    return (0..<6).map { line in
      var voice = [Float](repeating: 0, count: 6)
      let likeness = line < 3 ? 1 : own[line - 3]
      voice[line % 3] = likeness
      voice[line % 3 + 3] = (1 - likeness * likeness).squareRoot()
      return voice
    }
  }

  /// Hear them, one Stretch after another. If they are `alike`, everybody sounds the same in both
  /// of their lines. The rest is as in `FakeSpeakers`.
  static func speakers(
    alike: Bool = false, models commit: String = "1", failing fails: Bool = false,
    holding isHeld: Bool = false
  ) -> FakeSpeakers {
    let voices = voices(alike: alike)
    return FakeSpeakers(
      inStretches: (0..<3).map { stretch in
        let lines = [2 * stretch, 2 * stretch + 1]
        let start = TimeInterval(10 * stretch)
        return StretchVoices(
          turns: lines.enumerated().map { voice, line in
            SpeakerTurn(
              start: times[line].start - start, end: times[line].end - start, voice: voice)
          },
          embeddings: lines.map { voices[$0] })
      }, models: commit, failing: fails, holding: isHeld)
  }

  /// The same, heard as one Stretch.
  static var wholeStretch: StretchVoices {
    StretchVoices(
      turns: times.enumerated().map {
        SpeakerTurn(start: $0.element.start, end: $0.element.end, voice: $0.offset)
      },
      embeddings: voices(alike: false))
  }
}

/// Specify who a name goes to when the number of Speakers changes, where that is not plain from the
/// lines.
@Suite struct FollowingNamesTests {
  /// Guard one who only says something while another goes on: that one shares all of their time,
  /// and has no right to their name.
  @Test func leavesTheNameWithOneWhoIsOnlyHeardInCrossTalk() throws {
    let stretches = [
      StretchVoices(
        turns: [
          SpeakerTurn(start: 0, end: 60, voice: 0), SpeakerTurn(start: 10, end: 15, voice: 1),
        ],
        embeddings: [[1, 0, 0], [0, 1, 0]]),
      StretchVoices(
        turns: [SpeakerTurn(start: 60, end: 90, voice: 0)], embeddings: [[0.5, 0, 0.866]]),
    ]
    var labelling = Labelling(
      models: FakeSpeakers().models, turns: VoiceMatching.turns(in: stretches),
      stretches: stretches)
    #expect(labelling.turns.map(\.voice) == [0, 1, 2])
    labelling.name(1, "דנה")
    labelling.limitSpeakers(to: 2)
    #expect(labelling.turns.first { $0.start == 10 }.map { labelling.name(of: $0.voice) } == "דנה")
    #expect(labelling.name(of: labelling.turns[0].voice) == nil)
    labelling.name(labelling.turns[0].voice, "יואב")
    labelling.limitSpeakers(to: nil)
    #expect(labelling.names == [0: "יואב", 1: "דנה"])
  }

  /// Guard names against times that are not quite the same, as when Speakers are detected again.
  @Test func goesByMostOfTheSpeechAndNotAllOfIt() {
    let models = FakeSpeakers().models
    let former = Labelling(
      models: models,
      turns: [
        SpeakerTurn(start: 0, end: 10, voice: 0), SpeakerTurn(start: 10, end: 14, voice: 1),
        SpeakerTurn(start: 14, end: 20, voice: 2), SpeakerTurn(start: 40, end: 45, voice: 3),
      ], names: [0: "דנה", 1: "אבי", 2: "יואב", 3: "תמר"])
    let latter = Labelling(
      models: models,
      turns: [
        SpeakerTurn(start: 0.2, end: 6, voice: 5), SpeakerTurn(start: 6, end: 13, voice: 4),
        SpeakerTurn(start: 13.5, end: 21, voice: 4),
      ])
    // Nobody talks any more where the last did.
    #expect(latter.namesakes(in: former) == [5: 0, 4: 2])
  }

  @Test(arguments: [
    (1, 3, "Only 1 speaker was heard."), (3, 5, "Only 3 speakers were heard."), (3, 3, nil),
    (3, nil, nil), (4, 3, nil),
  ])
  func saysWhenFewerWereHeard(count: Int, limit: Int?, text: String?) {
    #expect(fewerSpeakersText(count, limit: limit) == text)
  }

  /// Guard Automatic, and what a caller may ask for, against a number that cannot be chosen.
  @Test func changesNothingForANumberThatCannotBeChosen() {
    let stretches = [
      StretchVoices(
        turns: [SpeakerTurn(start: 0, end: 5, voice: 0), SpeakerTurn(start: 5, end: 9, voice: 1)],
        embeddings: [[1, 0], [0, 1]])
    ]
    let before = Labelling(
      models: FakeSpeakers().models, turns: VoiceMatching.turns(in: stretches),
      stretches: stretches)
    for limit in [-1, 0, 1, 11] {
      var labelling = before
      labelling.limitSpeakers(to: limit)
      #expect(labelling == before)
    }
  }
}
