import Foundation
import Testing
import os

import TamlilCore

/// What a fake recognizer was asked to do, in the order it was asked.
private enum Request: Equatable {
  case start
  case accept(Block)
  case finish
}

/// Stand in for the speech engine: note every request, and answer with
/// scripted Segments when the audio is declared finished.
///
/// The requests are kept behind a lock, so that a test may read them while
/// the Transcription it started runs elsewhere.
private final class FakeRecognizer: Recognizer, Sendable {
  let script: [Segment]

  /// After how many accepted Blocks the person presses Cancel, if ever.
  let cancellationPoint: Int?

  /// Whether the very first Block is held until `letFirstBlockThrough()`.
  let holdsFirstBlock: Bool

  /// Yield once a first Block is being held.
  let firstBlockHeld: AsyncStream<Void>

  private let announceFirstBlockHeld: AsyncStream<Void>.Continuation
  private let firstBlockGate = DispatchSemaphore(value: 0)
  private let noted = OSAllocatedUnfairLock<[Request]>(initialState: [])

  /// Create a recognizer that will report having heard `script`.
  ///
  /// The Transcription is cancelled during its work once `cancellationPoint`
  /// Blocks have been accepted. With `holdingFirstBlock`, the recognizer
  /// stalls in its first Block, which keeps one Transcription running for
  /// as long as a test needs to request another.
  init(
    hearing script: [Segment] = [], cancellingAfter cancellationPoint: Int? = nil,
    holdingFirstBlock: Bool = false
  ) {
    self.script = script
    self.cancellationPoint = cancellationPoint
    self.holdsFirstBlock = holdingFirstBlock
    (firstBlockHeld, announceFirstBlockHeld) = AsyncStream.makeStream()
  }

  /// Start one stream that reports to this recognizer.
  func makeStream() -> FakeStream {
    note(.start)
    return FakeStream(recognizer: self)
  }

  /// Stall the calling thread, if this is the first Block and it is to be
  /// held, until a test lets it through.
  fileprivate func holdIfFirstBlock() {
    guard holdsFirstBlock, acceptedBlocks.count == 1 else { return }
    announceFirstBlockHeld.yield()
    firstBlockGate.wait()
  }

  /// Let the held first Block, and with it the Transcription, carry on.
  func letFirstBlockThrough() {
    firstBlockGate.signal()
  }

  /// Note one request made of a stream.
  fileprivate func note(_ request: Request) {
    noted.withLock { $0.append(request) }
  }

  /// Every request made so far, in order.
  var requests: [Request] {
    noted.withLock { $0 }
  }

  /// Every Block accepted so far, in order.
  var acceptedBlocks: [Block] {
    requests.compactMap { request in
      if case .accept(let block) = request { block } else { nil }
    }
  }
}

/// Relay what one stream is asked to the fake recognizer that started it.
private struct FakeStream: RecognizerStream {
  let recognizer: FakeRecognizer

  /// Note the Block, as the engine would decode it, and cancel the
  /// Transcription if this is the scripted moment.
  func accept(_ block: Block) {
    recognizer.note(.accept(block))
    recognizer.holdIfFirstBlock()
    if recognizer.acceptedBlocks.count == recognizer.cancellationPoint {
      withUnsafeCurrentTask { $0?.cancel() }
    }
  }

  /// Note the end of the audio and report the scripted Segments.
  func finish() -> [Segment] {
    recognizer.note(.finish)
    return recognizer.script
  }
}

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
  @Test func endsNoSegmentLaterThanTheRecordingDoes() async throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(hearing: [Segment(start: 1, end: 3.25, text: "בוקר טוב.")])

    let transcript = try await Transcriber(recognizer: recognizer).transcribe(recording)

    #expect(transcript.segments == [Segment(start: 1, end: 2.5, text: "בוקר טוב.")])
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
}
