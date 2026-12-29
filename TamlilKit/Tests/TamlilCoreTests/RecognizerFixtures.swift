import Foundation
import Testing
import os

import TamlilCore

/// What a fake recognizer was asked to do, in the order it was asked.
enum RecognizerRequest: Equatable {
  case start
  case accept(Block)
  case liveText
  case finish
}

/// Hold what is said in Recordings, each of which is told by the level of its samples.
final class Speech: Sendable {
  private let segments = OSAllocatedUnfairLock<[Float: [Segment]]>(initialState: [:])

  /// Have `segments` be said in the Recording whose every sample is `level`.
  func say(_ segments: [Segment], at level: Float) {
    self.segments.withLock { $0[level] = segments }
  }

  func segments(at level: Float) -> [Segment]? { segments.withLock { $0[level] } }
}

/// Stand in for the speech engine: note every request, and answer with
/// scripted Segments when the audio is declared finished.
///
/// The requests are kept behind a lock, so that a test may read them while
/// the Transcription it started runs elsewhere.
final class FakeRecognizer: Recognizer, Sendable {
  let script: [Segment]

  /// What is said in each Recording, in place of the script, for those that it knows.
  let speech: Speech?

  /// What is reported as recognized so far after each Block, in order.
  let liveScript: [LiveText]

  /// After how many accepted Blocks the person presses Cancel, if ever.
  let cancellationPoint: Int?

  /// Whether the very first Block is held until `letFirstBlockThrough()`.
  let holdsFirstBlock: Bool

  /// Whether the second Block is held until `letSecondBlockThrough()`.
  let holdsSecondBlock: Bool

  /// Whether the first Recording fails before any of it is heard.
  let failsFirstStream: Bool

  /// Yield once a first Block is being held.
  let firstBlockHeld: AsyncStream<Void>

  private let announceFirstBlockHeld: AsyncStream<Void>.Continuation
  private let firstBlockGate = DispatchSemaphore(value: 0)
  private let secondBlockGate = DispatchSemaphore(value: 0)
  private let noted = OSAllocatedUnfairLock<[RecognizerRequest]>(initialState: [])

  private let helped = OSAllocatedUnfairLock<[[String]]>(initialState: [])

  /// The words that each stream was helped by, in the order they were started.
  var wordsOfStreams: [[String]] { helped.withLock { $0 } }

  /// Create a recognizer that will report having heard `script`, or what `speech` knows of
  /// the Recording, and until
  /// then the text of `liveScript`, one entry per Block accepted. Once those
  /// run out, it reports no text.
  ///
  /// The Transcription is cancelled during its work once `cancellationPoint`
  /// Blocks have been accepted. With `holdingFirstBlock`, the recognizer
  /// stalls in its first Block, which keeps one Transcription running for
  /// as long as a test needs to request another. With `holdingSecondBlock`, it
  /// stalls in the next one, once what it reported after the first has gone
  /// out. With `failingFirstStream`, the first Transcription fails and any
  /// later one does not.
  init(
    hearing script: [Segment] = [], or speech: Speech? = nil, reporting liveScript: [LiveText] = [],
    cancellingAfter cancellationPoint: Int? = nil, holdingFirstBlock: Bool = false,
    holdingSecondBlock: Bool = false, failingFirstStream: Bool = false
  ) {
    self.script = script
    self.speech = speech
    self.liveScript = liveScript
    self.cancellationPoint = cancellationPoint
    self.holdsFirstBlock = holdingFirstBlock
    self.holdsSecondBlock = holdingSecondBlock
    self.failsFirstStream = failingFirstStream
    (firstBlockHeld, announceFirstBlockHeld) = AsyncStream.makeStream()
  }

  /// The scripted failure of a first stream.
  struct StreamFailure: Error {}

  /// Start one stream that reports to this recognizer, or fail to if this is
  /// the first and it is to fail.
  func makeStream(helpedBy words: [String]) throws -> FakeStream {
    note(.start)
    helped.withLock { $0.append(words) }
    if failsFirstStream, requests.count(where: { $0 == .start }) == 1 { throw StreamFailure() }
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

  /// Stall the calling thread, if this is the second Block and it is to be
  /// held, until a test lets it through.
  fileprivate func holdIfSecondBlock() {
    guard holdsSecondBlock, acceptedBlocks.count == 2 else { return }
    secondBlockGate.wait()
  }

  /// Let the held second Block, and with it the Transcription, carry on.
  func letSecondBlockThrough() {
    secondBlockGate.signal()
  }

  /// Note one request made of a stream.
  fileprivate func note(_ request: RecognizerRequest) {
    noted.withLock { $0.append(request) }
  }

  /// Every request made so far, in order.
  var requests: [RecognizerRequest] {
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
struct FakeStream: RecognizerStream {
  let recognizer: FakeRecognizer

  /// It hears each Block at once.
  var unheard: Int { 0 }

  /// Note the Block, as the engine would decode it, and cancel the
  /// Transcription if this is the scripted moment.
  func accept(_ block: Block, advance: (Int) -> Void) {
    recognizer.note(.accept(block))
    recognizer.holdIfFirstBlock()
    recognizer.holdIfSecondBlock()
    if recognizer.acceptedBlocks.count == recognizer.cancellationPoint {
      withUnsafeCurrentTask { $0?.cancel() }
    }
  }

  /// Note the question, and report the text scripted for the latest Block.
  var liveText: LiveText {
    recognizer.note(.liveText)
    let latest = recognizer.acceptedBlocks.count - 1
    return recognizer.liveScript.indices.contains(latest)
      ? recognizer.liveScript[latest] : LiveText()
  }

  /// Note the end of the audio and report the scripted Segments.
  func finish(advance: (Int) -> Void) -> [Segment] {
    // After the Recording comes silence.
    let level = recognizer.acceptedBlocks.compactMap(\.samples.first).last { $0 != 0 }
    recognizer.note(.finish)
    return level.flatMap { recognizer.speech?.segments(at: $0) } ?? recognizer.script
  }
}

extension Line {
  /// Create a Line that has one speech model, `model`, for the tests that need no other.
  convenience init(
    scheduler: (any BackgroundTaskScheduler)? = nil, speakers: (any SpeakerEngine)? = nil,
    stretchLength: TimeInterval = Stretch.length,
    longestSilence: Duration? = nil,
    model: ModelID = ModelID(repository: "owner/model", commit: "1", variant: "int8"),
    transcriber: @escaping @MainActor () async throws -> Transcriber<R>
  ) {
    self.init(
      scheduler: scheduler, speakers: speakers, stretchLength: stretchLength,
      longestSilence: longestSilence, model: { model },
      transcriber: { _ in try await transcriber() })
  }
}
