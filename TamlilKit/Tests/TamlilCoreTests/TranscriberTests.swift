import Foundation
import Testing
import os

import TamlilCore

/// Specify how a Transcription drives a recognizer over one Recording.
///
/// The tests run one after another because some stall a thread of the
/// concurrency pool inside the fake recognizer: run together on a machine
/// with few cores, they could stall every thread and never be released.
@Suite(.serialized) struct TranscriberTests {
  /// Guard the point of it all: the Segments the recognizer ended at
  /// pauses, in the order spoken, are the Transcript.
  @Test func returnsTheSegmentsTheRecognizerHeard() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 8, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let segments = [
      Segment(start: 0.5, end: 2, text: "בוקר טוב"),
      Segment(start: 4, end: 7.5, text: "מה שלומך?"),
    ]

    let transcript = try await Transcriber(recognizer: FakeRecognizer(hearing: segments))
      .transcribe(recording)

    #expect(transcript == Transcript(segments: segments))
  }

  /// Guard against times beyond the end of the Recording: the recognizer
  /// places a last token in the silence that is fed after the audio.
  @Test func placesNothingLaterThanTheEndOfTheRecording() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(hearing: [
      Segment(
        start: 1, end: 3.25, text: "בוקר טוב.",
        words: [Word(start: 1, text: "בוקר"), Word(start: 2.75, text: " טוב.")])
    ])

    let transcript = try await Transcriber(recognizer: recognizer).transcribe(recording)

    #expect(
      transcript.segments == [
        Segment(
          start: 1, end: 2.5, text: "בוקר טוב.",
          words: [Word(start: 1, text: "בוקר"), Word(start: 2.5, text: " טוב.")])
      ])
  }

  /// Guard what the progress bar shows: after each Block, the fraction of
  /// the Recording processed so far, ending at the whole of it.
  @Test func reportsTheFractionOfTheRecordingProcessedAfterEachBlock() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await Transcriber(recognizer: FakeRecognizer()).transcribe(recording) { fraction in
      reported.withLock { $0.append(fraction) }
    }

    #expect(reported.withLock { $0 } == [0.4, 0.8, 1])
  }

  /// Guard the progress bar for a Recording whose length in Blocks can only
  /// be estimated, because it is resampled: the fraction never goes back,
  /// and ends at the whole.
  @Test func reportsRisingProgressEndingAtTheWholeForAResampledRecording() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2, sampleRate: 44_100)], sampleRate: 44_100)
    defer { try? FileManager.default.removeItem(at: recording) }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await Transcriber(recognizer: FakeRecognizer()).transcribe(recording) { fraction in
      reported.withLock { $0.append(fraction) }
    }

    let fractions = reported.withLock { $0 }
    #expect(fractions == fractions.sorted())
    #expect(fractions.last == 1)
    #expect(fractions.first.map { $0 > 0.4 && $0 < 0.6 } == true)
  }

  /// Guard Cancel: the Transcription stops at the next Block instead of
  /// running to the end, and hands back no Transcript at all.
  @Test func stopsAtTheNextBlockWithoutAnyTextWhenCancelled() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 3, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(
      hearing: [Segment(start: 0, end: 1, text: "בוקר")], cancellingAfter: 1)

    let transcription = Task {
      try await Transcriber(recognizer: recognizer).transcribe(recording)
    }

    await #expect(throws: CancellationError.self) { try await transcription.value }
    #expect(recognizer.acceptedBlocks.count == 1)
    #expect(!recognizer.requests.contains(.finish))
  }

  /// Guard that silence is not a failure: a Recording in which the
  /// recognizer hears nothing finishes with an empty Transcript.
  @Test func finishesWithAnEmptyTranscriptWhenNothingIsHeard() async throws {
    let recording = try writeRecording(
      channels: [[Float](repeating: 0, count: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer()

    let transcript = try await Transcriber(recognizer: recognizer).transcribe(recording)

    #expect(transcript.segments.isEmpty)
    #expect(recognizer.requests.last == .finish)
  }

  /// Guard that a file which is not audio fails the Transcription, and does
  /// so before the recognizer is troubled with it.
  @Test func failsWithoutStartingTheRecognizerWhenTheRecordingIsNotAudio() async throws {
    let recording = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
    try Data("not audio".utf8).write(to: recording)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer()

    await #expect(throws: (any Error).self) {
      try await Transcriber(recognizer: recognizer).transcribe(recording)
    }
    #expect(recognizer.requests.isEmpty)
  }

  /// Guard one-at-a-time: a Transcription requested while another runs
  /// starts only once that one has finished.
  @Test func runsASecondTranscriptionOnlyAfterTheFirstHasFinished() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 0.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let transcriber = Transcriber(recognizer: recognizer)

    let first = Task { try await transcriber.transcribe(recording) }
    for await _ in recognizer.firstBlockHeld { break }
    let second = Task { try await transcriber.transcribe(recording) }
    // Long enough for the second Transcription to start, were it free to.
    try await Task.sleep(for: .milliseconds(100))
    recognizer.letFirstBlockThrough()
    _ = try await (first.value, second.value)

    let boundaries = recognizer.requests.filter { $0 == .start || $0 == .finish }
    #expect(boundaries == [.start, .finish, .start, .finish])
  }

  /// Guard what a shared Recording is refused on: the transcriber says it is
  /// busy while a Transcription runs, without the question having to wait
  /// for that Transcription, and says it is free again afterwards.
  @Test func saysWhetherATranscriptionIsRunning() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 0.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let transcriber = Transcriber(recognizer: recognizer)
    #expect(!transcriber.isTranscribing)

    let transcription = Task { try await transcriber.transcribe(recording) }
    for await _ in recognizer.firstBlockHeld { break }
    #expect(transcriber.isTranscribing)

    recognizer.letFirstBlockThrough()
    _ = try await transcription.value
    #expect(!transcriber.isTranscribing)
  }

  /// Guard against a Recording that fails leaving every later one refused.
  @Test func isFreeAgainAfterATranscriptionFails() async throws {
    let missing = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
    let transcriber = Transcriber(recognizer: FakeRecognizer())

    await #expect(throws: (any Error).self) { try await transcriber.transcribe(missing) }

    #expect(!transcriber.isTranscribing)
  }

  /// Guard Cancel once the Recording itself is used up: the Transcription
  /// still stops, short of asking the recognizer for its Segments.
  @Test func stopsWithoutAnyTextWhenCancelledDuringTheTrailingSilence() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 0.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(
      hearing: [Segment(start: 0, end: 1, text: "בוקר")], cancellingAfter: 2)

    let transcription = Task {
      try await Transcriber(recognizer: recognizer).transcribe(recording)
    }

    await #expect(throws: CancellationError.self) { try await transcription.value }
    #expect(recognizer.acceptedBlocks.count == 2)
    #expect(!recognizer.requests.contains(.finish))
  }

  /// Guard Cancel for a Transcription still waiting its turn: it ends
  /// without the recognizer ever starting on its Recording.
  @Test func neverStartsATranscriptionCancelledWhileItWaitsItsTurn() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 0.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(holdingFirstBlock: true)
    let transcriber = Transcriber(recognizer: recognizer)

    let first = Task { try await transcriber.transcribe(recording) }
    for await _ in recognizer.firstBlockHeld { break }
    let second = Task { try await transcriber.transcribe(recording) }
    second.cancel()
    recognizer.letFirstBlockThrough()

    _ = try await first.value
    await #expect(throws: CancellationError.self) { try await second.value }
    #expect(recognizer.requests.count { $0 == .start } == 1)
  }

  /// Guard what the model needs to transcribe a Recording to its last word:
  /// all of the audio in order, then 1.5 s of silence, and only then the end.
  @Test func feedsTheRecordingInBlocksThenOneAndAHalfSecondsOfSilence() async throws {
    let speech = tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)
    let recording = try writeRecording(channels: [speech], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer()

    _ = try await Transcriber(recognizer: recognizer).transcribe(recording)

    let silence = [Float](repeating: 0, count: 24_000)
    #expect(recognizer.acceptedBlocks.flatMap(\.samples) == speech + silence)
    #expect(recognizer.acceptedBlocks.prefix(3).map(\.samples.count) == [16_000, 16_000, 8_000])
    #expect(recognizer.acceptedBlocks.allSatisfy { $0.samples.count <= 16_000 })
    #expect(recognizer.requests.last == .finish)
    #expect(recognizer.requests.count { $0 == .finish } == 1)
  }

  /// Guard live text: after each Block of the Recording, whoever follows the
  /// Transcription hears the Segments ended so far and the line still being
  /// spoken, together with the fraction processed.
  @Test func reportsTheTextRecognizedSoFarAfterEachBlock() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let ended = Segment(start: 0.5, end: 1.5, text: "בוקר טוב")
    let live = [
      LiveText(unfinished: Segment(start: 0.5, end: 0.5, text: "בוקר")),
      LiveText(segments: [ended]),
      LiveText(segments: [ended], unfinished: Segment(start: 2, end: 2, text: "מה")),
    ]
    let recognizer = FakeRecognizer(
      hearing: [ended, Segment(start: 2, end: 2.5, text: "מה שלומך?")], reporting: live)
    let reported = OSAllocatedUnfairLock<[TranscriptionUpdate]>(initialState: [])

    _ = try await Transcriber(recognizer: recognizer).transcribe(
      recording,
      following: { update in reported.withLock { $0.append(update) } })

    #expect(
      reported.withLock { $0 } == [
        TranscriptionUpdate(fraction: 0.4, text: live[0]),
        TranscriptionUpdate(fraction: 0.8, text: live[1]),
        TranscriptionUpdate(fraction: 1, text: live[2]),
      ])
  }

  /// Guard that live text costs nothing in the result: a followed
  /// Transcription feeds the recognizer the same audio and returns the same
  /// Transcript as one that nobody follows, which never asks for live text.
  @Test func returnsTheSameTranscriptWhetherOrNotItIsFollowed() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let segments = [
      Segment(start: 0.5, end: 1, text: "בוקר טוב"),
      Segment(start: 2, end: 3.25, text: "מה שלומך?"),
    ]
    let live = [LiveText(unfinished: Segment(start: 0.5, end: 1, text: "בוקר"))]
    let followed = FakeRecognizer(hearing: segments, reporting: live)
    let unfollowed = FakeRecognizer(hearing: segments, reporting: live)

    let followedTranscript = try await Transcriber(recognizer: followed)
      .transcribe(recording, following: { _ in })
    let transcript = try await Transcriber(recognizer: unfollowed).transcribe(recording)

    #expect(followedTranscript == transcript)
    #expect(followed.requests.filter { $0 != .liveText } == unfollowed.requests)
    #expect(!unfollowed.requests.contains(.liveText))
  }
}
