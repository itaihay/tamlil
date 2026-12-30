import Foundation
import Testing
import os

import TamlilCore

/// Specify what the **Transcribe Recording** Action hands back to a
/// shortcut, reports while it works, and fails with.
///
/// The tests run one after another for the reason `TranscriberTests` gives:
/// some stall a thread of the concurrency pool inside the fake recognizer.
@Suite(.serialized) struct TranscribeRecordingActionTests {
  /// Make an Action with a Line of its own.
  private func action(
    hearing recognizer: FakeRecognizer
  ) async -> TranscribeRecordingAction<FakeRecognizer> {
    await TranscribeRecordingAction(line: Line { Transcriber(recognizer: recognizer) })
  }

  /// Guard what a shortcut receives by default: one line per Segment, each
  /// led by the time at which it starts.
  @Test func returnsOneTimestampedLinePerSegment() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(hearing: [
      Segment(start: 0.5, end: 1, text: "בוקר טוב"),
      Segment(start: 1.5, end: 2, text: "מה שלומך?"),
    ])

    let text = try await action(hearing: recognizer)
      .text(of: recording, includingTimestamps: true)

    #expect(text == "[0:00] בוקר טוב\n[0:01] מה שלומך?")
  }

  /// Guard the switch turned off: the same lines, without the prefix.
  @Test func returnsTheSameLinesWithoutAPrefixWhenTimestampsAreNotWanted() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(hearing: [
      Segment(start: 0.5, end: 1, text: "בוקר טוב"),
      Segment(start: 1.5, end: 2, text: "מה שלומך?"),
    ])

    let text = try await action(hearing: recognizer)
      .text(of: recording, includingTimestamps: false)

    #expect(text == "בוקר טוב\nמה שלומך?")
  }

  /// Guard the words of the Tags that a shortcut chose, and that there are none otherwise.
  @Test func helpsTheTranscriptionWithWordsOnlyWhenThereAreSome() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 1, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer()
    let action = await action(hearing: recognizer)

    _ = try await action.text(of: recording, includingTimestamps: true)
    _ = try await action.text(
      of: recording, includingTimestamps: true, helpedBy: ["ביהולדר", "אלדריץ' בלאסט"])

    #expect(recognizer.wordsOfStreams == [[], ["ביהולדר", "אלדריץ' בלאסט"]])
  }

  /// Guard what ADR 0001 rests on: the Action reports how far it has got
  /// throughout, not once at the end, so the system does not withdraw a
  /// long-running intent that has gone quiet.
  @Test func reportsProgressThroughoutTheRecordingEndingAtTheWhole() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await action(hearing: FakeRecognizer())
      .text(of: recording, includingTimestamps: true) { fraction in
        reported.withLock { $0.append(fraction) }
      }

    #expect(reported.withLock { $0 } == [0.4, 0.8, 1])
  }

  /// Guard a Recording with no speech in it: the Action succeeds and hands
  /// the shortcut empty text, rather than failing.
  @Test func returnsEmptyTextWhenNoSpeechIsHeard() async throws {
    let recording = try writeRecording(
      channels: [[Float](repeating: 0, count: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }

    let text = try await action(hearing: FakeRecognizer())
      .text(of: recording, includingTimestamps: true)

    #expect(text.isEmpty)
  }

  /// Guard an unreadable Recording: the Action fails with the sentence the
  /// shortcut shows, not with whatever the audio layer happened to throw.
  @Test func failsWithTheUnsupportedFormatMessageWhenTheRecordingCannotBeRead() async throws {
    let recording = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
    try Data("not audio".utf8).write(to: recording)
    defer { try? FileManager.default.removeItem(at: recording) }

    await #expect(throws: TranscriptionFailure.unreadableRecording) {
      try await action(hearing: FakeRecognizer())
        .text(of: recording, includingTimestamps: true)
    }
    #expect(
      TranscriptionFailure.unreadableRecording.message
        == "This recording's format isn't supported.")
  }

  /// Guard a stopped shortcut: the Transcription is cancelled and stays a
  /// cancellation, rather than being reported as an unreadable Recording.
  @Test func cancelsTheTranscriptionWithoutFailingItWhenTheShortcutIsStopped() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 3, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(
      hearing: [Segment(start: 0, end: 1, text: "בוקר")], cancellingAfter: 1)

    let action = Task {
      try await action(hearing: recognizer)
        .text(of: recording, includingTimestamps: true)
    }

    await #expect(throws: CancellationError.self) { try await action.value }
    #expect(recognizer.acceptedBlocks.count == 1)
    #expect(!recognizer.requests.contains(.finish))
  }

  /// Guard a speech model that cannot be loaded: the shortcut fails with the
  /// sentence for that, and does not blame the Recording.
  @Test func failsWithTheModelMessageWhenTheSpeechModelCannotBeLoaded() async throws {
    let line = await Line<FakeRecognizer> { throw CocoaError(.fileNoSuchFile) }

    await #expect(throws: TranscriptionFailure.modelUnavailable) {
      try await TranscribeRecordingAction(line: line)
        .text(of: URL(filePath: "/recording.m4a"), includingTimestamps: true)
    }
  }

  /// Guard the one Line the Action and the app's screens share: the Action is next
  /// after the Transcription that is running, ahead of those that are waiting.
  @Test func goesNextInTheLine() async throws {
    let recordings = try [0.1, 0.2, 0.3].map { level in
      try writeRecording(
        channels: [[Float](repeating: level, count: 8_000)], sampleRate: 16_000)
    }
    defer { for recording in recordings { try? FileManager.default.removeItem(at: recording) } }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let line = await Line { Transcriber(recognizer: recognizer) }

    _ = await line.transcribe(recordings[0], .atEnd, for: .screen)
    for await _ in recognizer.firstBlockHeld { break }
    let waiting = await line.transcribe(recordings[1], .atEnd, for: .screen)
    let action = Task {
      try await TranscribeRecordingAction(line: line)
        .text(of: recordings[2], includingTimestamps: true)
    }
    // Long enough for the Action to have asked.
    try await Task.sleep(for: .milliseconds(100))
    recognizer.letFirstBlockThrough()
    _ = try await action.value
    _ = await waiting.ending

    let heard = recognizer.acceptedBlocks.compactMap(\.samples.first).filter { $0 != 0 }
    #expect(heard == [0.1, 0.3, 0.2])
  }

  // MARK: - Speakers

  /// A question and its answer in one Segment, which is what splitting is for, and what is said
  /// next.
  private static let conversation = [
    Segment(
      start: 0.1, end: 1.6, text: "כמה זמן? שעה.",
      words: [
        Word(start: 0.1, text: "כמה"), Word(start: 0.5, text: " זמן?"),
        Word(start: 1.6, text: " שעה."),
      ]),
    Segment(start: 3, end: 3.5, text: "תודה", words: [Word(start: 3, text: "תודה")]),
  ]

  /// Who says it: one person asks and thanks, and another answers.
  private static let turns = [
    SpeakerTurn(start: 0, end: 1, voice: 1), SpeakerTurn(start: 1.4, end: 2.5, voice: 0),
    SpeakerTurn(start: 2.9, end: 4, voice: 1),
  ]

  /// Return a Line in which the conversation is heard, and its Speakers by `speakers`.
  private func line(
    with speakers: FakeSpeakers?, holdingFirstBlock: Bool = false
  ) async -> (line: Line<FakeRecognizer>, recognizer: FakeRecognizer) {
    let recognizer = FakeRecognizer(
      hearing: Self.conversation, holdingFirstBlock: holdingFirstBlock)
    return (await Line(speakers: speakers) { Transcriber(recognizer: recognizer) }, recognizer)
  }

  /// Write a Recording of `seconds`, a Block for each.
  private func recording(seconds: Double = 4) throws -> URL {
    try writeRecording(
      channels: [tone(frequency: 440, seconds: seconds, sampleRate: 16_000)], sampleRate: 16_000)
  }

  /// Wait until `isSo`, or give up.
  private func wait(
    _ location: SourceLocation = #_sourceLocation, until isSo: () async -> Bool
  ) async throws {
    for _ in 0..<400 {
      if await isSo() { return }
      try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("It never came about.", sourceLocation: location)
  }

  /// Guard both switches together: the lines are led by their Speakers and split between them, as
  /// on the screen, with their times or without.
  @Test(arguments: [
    (true, "[0:00] דובר 1: כמה זמן?\n[0:01] דובר 2: שעה.\n[0:03] דובר 1: תודה"),
    (false, "דובר 1: כמה זמן?\nדובר 2: שעה.\nדובר 1: תודה"),
  ])
  func labelsTheLinesWithTheirSpeakers(
    _ includingTimestamps: Bool, _ expected: String
  ) async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }

    let text = try await TranscribeRecordingAction(
      line: line(with: FakeSpeakers(hearing: Self.turns)).line
    )
    .text(of: recording, includingTimestamps: includingTimestamps, detectingSpeakers: true)

    #expect(text == expected)
  }

  /// Guard the shortcuts there are already: without the switch nobody is looked for, and the lines
  /// are the Segments.
  @Test func looksForNoSpeakersUnlessAsked() async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }
    let speakers = FakeSpeakers(hearing: Self.turns)

    let text = try await TranscribeRecordingAction(line: line(with: speakers).line)
      .text(of: recording, includingTimestamps: true)

    #expect(text == "[0:00] כמה זמן? שעה.\n[0:03] תודה")
    #expect(speakers.requests.isEmpty)
  }

  /// Guard the text against the Speakers: if their models fail or can't be loaded, hear nobody, or
  /// are not there at all, the shortcut gets the text as it is without them.
  @Test(arguments: [FakeSpeakers(failing: true), FakeSpeakers(), nil])
  func returnsTheTextAloneWhenSpeakersCannotBeDetected(_ speakers: FakeSpeakers?) async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }

    let text = try await TranscribeRecordingAction(line: line(with: speakers).line)
      .text(of: recording, includingTimestamps: true, detectingSpeakers: true)

    #expect(text == "[0:00] כמה זמן? שעה.\n[0:03] תודה")
  }

  /// Guard one account of both parts (ADR 0001): it goes on through the Speaker Detection, never
  /// goes back, and is at the whole only at the end.
  @Test func reportsProgressThroughoutBothParts() async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }
    let speakers = FakeSpeakers(hearing: Self.turns, reporting: [0.25, 0.5, 1])
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await TranscribeRecordingAction(line: line(with: speakers).line)
      .text(of: recording, includingTimestamps: true, detectingSpeakers: true) { fraction in
        reported.withLock { $0.append(fraction) }
      }

    let fractions = reported.withLock { $0 }
    // Four Blocks, the start of the detection, and what the engine says.
    #expect(fractions.count == 8)
    #expect(fractions == fractions.sorted())
    #expect(fractions.firstIndex(of: 1) == 7)
  }

  /// Guard a shortcut that is stopped, or a run that the system ends, while Speakers are being
  /// detected: it gives no text, though that is there, and the next in the Line has its turn once
  /// the Stretch in hand is done. The next Stretch is never searched.
  @Test(arguments: [false, true])
  func givesNoTextWhenItIsStoppedWhileDetectingSpeakers(_ fails: Bool) async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }
    let speakers = FakeSpeakers(hearing: Self.turns, failing: fails, holding: true)
    let recognizer = FakeRecognizer(hearing: Self.conversation)
    let line = await Line(speakers: speakers, stretchLength: 1) {
      Transcriber(recognizer: recognizer)
    }
    let run = Task {
      try await TranscribeRecordingAction(line: line)
        .text(of: recording, includingTimestamps: true, detectingSpeakers: true)
    }
    try await wait { speakers.searches.count == 1 }

    run.cancel()

    await #expect(throws: CancellationError.self) { try await run.value }
    let next = await line.transcribe(recording, .atEnd, for: .shortcut)
    speakers.letThrough()
    guard case .finished = await next.ending else {
      Issue.record("The next in the Line did not have its turn.")
      return
    }
    #expect(speakers.searches.count == 1)
  }

  // MARK: - The number of Speakers

  /// Return whose line each of the meeting is in the text that a shortcut gets for it, by their
  /// numbers, with `limit` as the number it was given. The meeting is heard as three Stretches.
  private func speakersOfTheMeeting(atMost limit: Int?) async throws -> [Int] {
    let recording = try recording(seconds: 30)
    defer { try? FileManager.default.removeItem(at: recording) }
    let line = await Line(speakers: Meeting.speakers(), stretchLength: 10) {
      Transcriber(recognizer: FakeRecognizer(hearing: Meeting.segments))
    }
    let text = try await TranscribeRecordingAction(line: line).text(
      of: recording, includingTimestamps: false, detectingSpeakers: true, speakerLimit: limit)
    return text.split(separator: "\n").compactMap { line in
      line.split(separator: ":").first?.split(separator: " ").last.flatMap { Int($0) }
    }
  }

  /// Guard the number, by which the voices of all Stretches are grouped: there are no more Speakers
  /// than that, nobody is divided to make it up, and without one it is as before.
  @Test(arguments: [
    (nil, [1, 2, 3, 4, 5, 6]), (3, [1, 2, 3, 1, 2, 3]), (10, [1, 2, 3, 4, 5, 6]),
  ])
  func labelsTheLinesWithAtMostThatManySpeakers(
    _ limit: Int?, _ expected: [Int]
  ) async throws {
    #expect(try await speakersOfTheMeeting(atMost: limit) == expected)
  }

  /// Guard the smallest number there is, for which different voices are put together.
  @Test func labelsTheLinesWithTwoSpeakersAtMost() async throws {
    #expect(try await Set(speakersOfTheMeeting(atMost: 2)) == [1, 2])
  }

  /// Guard a number that can't be chosen: the shortcut is told which can, and nothing has been
  /// started for it, not even the loading of a model.
  @Test(arguments: [Int.min, -1, 0, 1, 11, .max])
  func refusesANumberOfSpeakersThatCannotBeChosen(_ limit: Int) async throws {
    let loads = OSAllocatedUnfairLock(initialState: 0)
    let speakers = FakeSpeakers(hearing: Self.turns)
    let line = await Line(speakers: speakers) {
      loads.withLock { $0 += 1 }
      return Transcriber(recognizer: FakeRecognizer())
    }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    await #expect(throws: TranscriptionFailure.speakerLimitNotAllowed) {
      try await TranscribeRecordingAction(line: line).text(
        of: URL(filePath: "/recording.m4a"), includingTimestamps: true, detectingSpeakers: true,
        speakerLimit: limit
      ) { fraction in
        reported.withLock { $0.append(fraction) }
      }
    }

    #expect(loads.withLock { $0 } == 0)
    #expect(speakers.requests.isEmpty)
    #expect(reported.withLock { $0 }.isEmpty)
    #expect(
      TranscriptionFailure.speakerLimitNotAllowed.message
        == "The number of speakers can be from 2 to 10, or empty for Automatic.")
  }

  /// Guard a shortcut that has a number but looks for no Speakers: whatever the number is, the text
  /// is the same as without it.
  @Test(arguments: [0, 3, 11])
  func ignoresTheNumberUnlessSpeakersAreDetected(_ limit: Int) async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }
    let speakers = FakeSpeakers(hearing: Self.turns)

    let text = try await TranscribeRecordingAction(line: line(with: speakers).line)
      .text(of: recording, includingTimestamps: true, speakerLimit: limit)

    #expect(text == "[0:00] כמה זמן? שעה.\n[0:03] תודה")
    #expect(speakers.requests.isEmpty)
  }

  // MARK: - What is left behind

  /// Guard ADR 0003: nothing of it is in the Library that shares the Line, nor on its disk.
  @Test func savesNothing() async throws {
    let recording = try recording()
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { for file in [recording, root] { try? FileManager.default.removeItem(at: file) } }
    let line = await line(with: FakeSpeakers(hearing: Self.turns)).line
    let library = await Library(directory: root, line: line)
    let before = try? FileManager.default.subpathsOfDirectory(atPath: root.path)

    _ = try await TranscribeRecordingAction(line: line).text(
      of: recording, includingTimestamps: true, detectingSpeakers: true, speakerLimit: 2)

    #expect(await library.isEmpty)
    #expect((try? FileManager.default.subpathsOfDirectory(atPath: root.path)) == before)
  }

  // MARK: - When nothing moves

  /// Guard the longest silence of all, in which the engine first searches a Stretch for speech: the
  /// system hears from the Action all the same, further each time, and never of the whole.
  @Test func reportsWhileTheEngineIsSilent() async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }
    let speakers = FakeSpeakers(hearing: Self.turns, reporting: [0.5], holding: true)
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])
    let action = TranscribeRecordingAction(
      line: await line(with: speakers).line, longestSilence: .milliseconds(10))
    let run = Task {
      try await action.text(
        of: recording, includingTimestamps: true, detectingSpeakers: true
      ) { fraction in
        reported.withLock { $0.append(fraction) }
      }
    }
    try await wait { speakers.searches.count == 1 }
    let before = reported.withLock { $0.count }
    try await wait { reported.withLock { $0.count } >= before + 5 }

    let silent = reported.withLock { $0 }.suffix(4)
    #expect(Set(silent).count == 4)
    #expect(silent.allSatisfy { $0 < 1 })
    speakers.letThrough()
    _ = try await run.value
    let fractions = reported.withLock { $0 }
    #expect(fractions == fractions.sorted())
  }

  /// Guard the same silence of what a screen asked for, which the system would end in the
  /// background: its task moves on all the same, and never to the end.
  @MainActor @Test func movesTheBackgroundTaskWhileTheEngineIsSilent() async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }
    let scheduler = FakeScheduler()
    let recognizer = FakeRecognizer(hearing: Self.conversation)
    let speakers = FakeSpeakers(hearing: Self.turns, reporting: [0.5], holding: true)
    let line = Line(scheduler: scheduler, speakers: speakers, longestSilence: .milliseconds(10)) {
      Transcriber(recognizer: recognizer)
    }
    let work = line.transcribe(
      recording, .atEnd, for: .screen, speakers: SpeakerRequest(isOn: true))
    let task = scheduler.launch()
    var seen: Set<Int64> = []
    for _ in 0..<400 where seen.count < 5 {
      if !speakers.searches.isEmpty { seen.insert(task.progress.completedUnitCount) }
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(seen.count == 5)
    #expect(!task.progress.isFinished)
    speakers.letThrough()
    _ = await work.ending
    #expect(task.completions == [true])
  }

  /// Guard the wait for its turn: the system hears from the Action when what is ahead of it gets
  /// further, and also when that is silent, and never that it has gone back once its turn comes.
  @Test(arguments: [nil, Duration.milliseconds(10)])
  func reportsWhileItWaitsItsTurn(_ longestSilence: Duration?) async throws {
    let recording = try recording()
    defer { try? FileManager.default.removeItem(at: recording) }
    let (line, recognizer) = await line(
      with: FakeSpeakers(hearing: Self.turns), holdingFirstBlock: true)
    // For a shortcut too, since a screen may skip reports.
    _ = await line.transcribe(recording, .atEnd, for: .shortcut)
    for await _ in recognizer.firstBlockHeld { break }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])
    let action = TranscribeRecordingAction(line: line, longestSilence: longestSilence)
    let run = Task {
      try await action.text(of: recording, includingTimestamps: true) { fraction in
        reported.withLock { $0.append(fraction) }
      }
    }
    try await wait { await line.underwayCount == 2 }
    if longestSilence != nil {
      try await wait { reported.withLock { $0.count } >= 3 }
    }

    recognizer.letFirstBlockThrough()
    _ = try await run.value

    let fractions = reported.withLock { $0 }
    #expect(fractions == fractions.sorted())
    #expect(fractions.first ?? 0 > 0)
    // Four Blocks of the one ahead, and four of its own.
    if longestSilence == nil {
      #expect(fractions.count == 8)
      #expect(Set(fractions).count == 8)
    }
  }
}
