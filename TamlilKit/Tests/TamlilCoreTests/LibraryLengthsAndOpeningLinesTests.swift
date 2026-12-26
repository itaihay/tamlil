import Foundation
import Testing

import TamlilCore

/// Specify what the Library tells of a Recording without it being opened: how long it
/// is and how its Transcript begins.
extension LibraryTests {
  // MARK: Lengths

  /// Guard the length being there from the start and staying, whatever becomes of the
  /// Transcription.
  @Test func tellsTheLengthOfARecordingInEveryState() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)

    let running = try await add(recording("one", level: 0.1, seconds: 2.5), to: library)
    let waiting = try await add(recording("two", level: 0.2, seconds: 0.5), to: library)
    #expect(running.length == 2.5)
    #expect(waiting.length == 0.5)
    for await _ in recognizer.firstBlockHeld { break }
    #expect(library.entries.map(\.state) == [.waiting, .transcribing])
    #expect(library.entries.map(\.length) == [0.5, 2.5])

    library.cancel(waiting.id)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(library.entries.map(\.state) == [.cancelled, .finished])
    #expect(library.entries.map(\.length) == [0.5, 2.5])
  }

  // MARK: Opening lines

  /// Guard the opening line of an Entry: it comes with the Transcript and not before,
  /// and has no timestamp although those are shown.
  @Test func opensWithTheFirstWordsOfTheTranscriptOnceThatIsFinished() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let entry = try await add(recording("memo"), to: library)
    #expect(entry.openingLine == nil)
    for await _ in recognizer.firstBlockHeld { break }
    #expect(library.entries.map(\.openingLine) == [nil])

    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.entries.map(\.openingLine) == ["בוקר טוב מה שלומך?"])
  }

  /// Guard a shared Recording that is saved: both are there at once, since its
  /// Transcript is.
  @Test func tellsTheLengthAndTheOpeningLineOfASavedSharedRecording() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()

    let addition = await library.save(
      try recording("shared", seconds: 1.5), with: Transcript(segments: segments),
      options: TranscriptionOptions(includesTimestamps: true))

    let entry = try #require(library.entries.first)
    #expect(addition == .added(entry))
    #expect(entry.length == 1.5)
    #expect(entry.openingLine == "בוקר טוב מה שלומך?")
  }

  /// Guard a Recording in which nothing was said: there is no line to show, not even an
  /// empty one, also after a restart.
  @Test func hasNoOpeningLineWithoutSpeech() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: []))
    _ = try await add(recording("silence"), to: library)
    try await wait { !library.isUnderway }

    #expect(library.entries.map(\.state) == [.finished])
    #expect(library.entries.map(\.openingLine) == [nil])
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard the opening line staying a line: a long Transcript is not kept twice, no word
  /// is cut in two, and nothing in the text starts another line.
  @Test func keepsOnlyTheStartOfALongTranscript() async throws {
    defer { removeRoot() }
    let long = [
      Segment(start: 0, end: 1, text: "אז\nככה"),
      Segment(start: 1, end: 9, text: Array(repeating: "ארבע", count: 500).joined(separator: " ")),
    ]
    let library = openLibrary(hearing: FakeRecognizer(hearing: long))
    _ = try await add(recording("lecture"), to: library)
    try await wait { !library.isUnderway }

    let line = try #require(library.entries.first?.openingLine)
    #expect(line.hasPrefix("אז ככה ארבע ארבע"))
    #expect(line.hasSuffix(" ארבע"))
    #expect((80...120).contains(line.count))
  }

  /// Guard the list against reading Transcripts and audio: both facts are kept with the
  /// Entry, and are there after a restart although the files they came from are gone.
  @Test func tellsBothAfterARestartWithoutReadingTheTranscriptOrTheAudio() async throws {
    defer { removeRoot() }
    let closed = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let entry = try await add(recording("memo"), to: closed)
    try await wait { !closed.isUnderway }
    let folder = root.appending(path: "Library/Entries/\(entry.id.uuidString)")
    try FileManager.default.removeItem(at: folder.appending(path: "Transcripts"))
    try FileManager.default.removeItem(at: folder.appending(path: "audio.wav"))

    let library = openLibraryWithoutAModel()

    #expect(library.entries == closed.entries)
    #expect(library.entries.map(\.length) == [0.5])
    #expect(library.entries.map(\.openingLine) == ["בוקר טוב מה שלומך?"])
  }

  // MARK: Entries of earlier versions

  /// Put an Entry named `name` on disk as the version before lengths and opening lines
  /// did, and return its id. It has the Recording `audio`, if any, and is finished if
  /// `spoken` says what its one Segment is, or that there is none. The JSON is what that
  /// version wrote, and must not be brought up to date with the code.
  @discardableResult
  private func saveEntryOfTheVersionBefore(
    named name: String, addedAt dateAdded: Int = 800_000_000, audio: URL?, spoken: String?
  ) throws -> UUID {
    let id = UUID()
    let folder = root.appending(path: "Library/Entries/\(id.uuidString)")
    let transcripts = folder.appending(path: "Transcripts")
    try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
    let details = """
      {"formatVersion":4,"name":"\(name)","dateAdded":\(dateAdded),"audioDigest":"\(id)",\
      "audioFile":"audio.wav","state":"\(spoken == nil ? "interrupted" : "finished")",\
      "includesTimestamps":false}
      """
    try Data(details.utf8).write(to: folder.appending(path: "details.json"))
    if let audio {
      try FileManager.default.copyItem(at: audio, to: folder.appending(path: "audio.wav"))
    }
    if let spoken {
      let segment = #"{"start":0.1,"end":0.2,"text":"\#(spoken)"}"#
      let transcript = """
        {"formatVersion":2,"model":{"repository":"owner/model","commit":"1","variant":"int8"},\
        "segments":[\(spoken.isEmpty ? "" : segment)]}
        """
      try Data(transcript.utf8).write(
        to: transcripts.appending(path: "owner--model@1@int8.json"))
    }
    return id
  }

  /// Guard what is already on people's phones: it is listed at once and gets both a
  /// little later, from what is saved and not by being transcribed again. They are then
  /// kept, so the next launch has them from the start.
  @Test func findsOutBothForAnEntrySavedByAnEarlierVersion() async throws {
    defer { removeRoot() }
    let id = try saveEntryOfTheVersionBefore(
      named: "memo", audio: recording("memo", seconds: 1.5), spoken: "בוקר טוב")
    let recognizer = FakeRecognizer(hearing: segments)

    let library = openLibrary(hearing: recognizer)
    #expect(library.entries.map(\.name) == ["memo"])
    try await wait { library.entries.first?.openingLine != nil }

    #expect(library.entries.map(\.length) == [1.5])
    #expect(library.entries.map(\.openingLine) == ["בוקר טוב"])
    #expect(library.entries.map(\.state) == [.finished])
    #expect(recognizer.requests.isEmpty)

    let transcripts = root.appending(path: "Library/Entries/\(id.uuidString)/Transcripts")
    try FileManager.default.removeItem(at: transcripts)
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard the earlier Entries that have no opening line to find, which get their
  /// length all the same.
  @Test func findsOutOnlyTheLengthOfAnEarlierEntryWithoutSpeechOrTranscript() async throws {
    defer { removeRoot() }
    let audio = try recording("memo", seconds: 1.5)
    try saveEntryOfTheVersionBefore(
      named: "silence", addedAt: 800_000_002, audio: audio, spoken: "")
    try saveEntryOfTheVersionBefore(
      named: "cut short", addedAt: 800_000_001, audio: audio, spoken: nil)

    let library = openLibraryWithoutAModel()
    try await wait { library.entries.allSatisfy { $0.length != nil } }

    #expect(library.entries.map(\.name) == ["silence", "cut short"])
    #expect(library.entries.map(\.length) == [1.5, 1.5])
    #expect(library.entries.map(\.openingLine) == [nil, nil])
    #expect(openLibraryWithoutAModel().entries == library.entries)
  }

  /// Guard an Entry whose audio cannot be read: it shows everything else, holds up none
  /// behind it, and gets its length at a later launch if the audio can be read then.
  @Test func showsTheRestOfAnEarlierEntryWhoseLengthCannotBeRead() async throws {
    defer { removeRoot() }
    let audio = try recording("memo", seconds: 1.5)
    let id = try saveEntryOfTheVersionBefore(
      named: "damaged", addedAt: 800_000_002, audio: nil, spoken: "בוקר טוב")
    try saveEntryOfTheVersionBefore(
      named: "sound", addedAt: 800_000_001, audio: audio, spoken: "מה שלומך?")

    let library = openLibraryWithoutAModel()
    try await wait { library.entries.last?.length != nil }
    #expect(library.entries.map(\.name) == ["damaged", "sound"])
    #expect(library.entries.map(\.length) == [nil, 1.5])
    #expect(library.entries.map(\.openingLine) == ["בוקר טוב", "מה שלומך?"])

    try FileManager.default.copyItem(
      at: audio, to: root.appending(path: "Library/Entries/\(id.uuidString)/audio.wav"))
    let reopened = openLibraryWithoutAModel()
    try await wait { reopened.entries.first?.length != nil }
    #expect(reopened.entries.map(\.length) == [1.5, 1.5])
  }

  /// Guard what the person does to an earlier Entry before it has been looked at: a new
  /// name and Tag are kept beside what is found out, and a deleted Entry stays deleted.
  @Test func leavesAloneWhatIsDoneToAnEarlierEntryMeanwhile() async throws {
    defer { removeRoot() }
    let audio = try recording("memo", seconds: 1.5)
    let deleted = try saveEntryOfTheVersionBefore(
      named: "one", addedAt: 800_000_002, audio: audio, spoken: "בוקר טוב")
    let changed = try saveEntryOfTheVersionBefore(
      named: "two", addedAt: 800_000_001, audio: audio, spoken: "מה שלומך?")

    let library = openLibraryWithoutAModel()
    try library.delete(deleted)
    #expect(library.rename(changed, to: "Team meeting"))
    try library.putTag(named: "Budget", on: [changed])
    try await wait { library.entries.first?.length != nil }

    let entry = try #require(library.entries.first)
    #expect(entry.name == "Team meeting")
    #expect(entry.tags.map(\.name) == ["Budget"])
    #expect(!entry.options.includesTimestamps)
    #expect(entry.openingLine == "מה שלומך?")
    #expect(openLibraryWithoutAModel().entries == [entry])
  }

  /// Guard deleting several earlier Entries, one of them in a Folder that goes too, while
  /// they are being looked at: none comes back, on screen or on disk, once those left have
  /// got what they lacked.
  @Test func bringsBackNoneOfSeveralEarlierEntriesDeletedMeanwhile() async throws {
    defer { removeRoot() }
    let audio = try recording("memo", seconds: 1.5)
    let first = try saveEntryOfTheVersionBefore(
      named: "one", addedAt: 800_000_004, audio: audio, spoken: "בוקר טוב")
    let second = try saveEntryOfTheVersionBefore(
      named: "two", addedAt: 800_000_003, audio: audio, spoken: "בוקר טוב")
    let inner = try saveEntryOfTheVersionBefore(
      named: "three", addedAt: 800_000_002, audio: audio, spoken: "בוקר טוב")
    try saveEntryOfTheVersionBefore(
      named: "four", addedAt: 800_000_001, audio: audio, spoken: "מה שלומך?")

    let library = openLibraryWithoutAModel()
    let work = try library.makeFolder(named: "Work", in: nil)
    try library.move(entries: [inner], folders: [], to: work)
    // The first is being looked at from here on.
    await Task.yield()
    try library.delete(entries: [first, second], folders: [work], keepingContents: false)
    try await wait { library.entries.last?.openingLine != nil }

    #expect(library.entries.map(\.name) == ["four"])
    #expect(openLibraryWithoutAModel().entries == library.entries)
    let kept = try FileManager.default.contentsOfDirectory(
      atPath: root.appending(path: "Library/Entries").path)
    #expect(kept.count == 1)
  }
}
