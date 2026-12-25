import Foundation
import os

/// Turn streamed speech into text.
///
/// This is the seam between the Transcription logic and the speech engine:
/// the engine target supplies the real recognizer, and tests a scripted one.
public protocol Recognizer {
  associatedtype Stream: RecognizerStream

  /// Start recognizing one Recording, independently of any other stream.
  func makeStream() throws -> Stream
}

/// Recognize the speech of one Recording, fed in order from start to end.
public protocol RecognizerStream {
  /// Take in the next Block of the Recording.
  mutating func accept(_ block: Block)

  /// What has been recognized in the Blocks taken in so far.
  ///
  /// Asking for it leaves the recognition as it was, so `finish()` returns
  /// the same Segments however often it is asked, beginning with the ended
  /// ones reported here. It is asked for up to once per Block, and only when
  /// somebody follows the Transcription.
  var liveText: LiveText { get }

  /// Declare the audio complete and return every Segment recognized in it,
  /// in the order spoken, where a Segment ends at each pause in the speech,
  /// or wherever else the recognizer chooses to end one.
  ///
  /// Nothing may be asked of the stream afterwards.
  mutating func finish() -> [Segment]
}

/// Run Transcriptions against one recognizer, one at a time.
///
/// Being an actor is what makes a Transcription requested while another is
/// running wait its turn: the recognizer never serves two Recordings at
/// once, whoever asks. That holds only among requests made of one instance,
/// so everything that transcribes with a recognizer shares one transcriber.
///
/// A Transcription is synchronous work on this actor: it occupies one thread
/// of the concurrency pool from start to end, which is tolerable only
/// because no more than one runs at a time.
public actor Transcriber<R: Recognizer & Sendable> {
  /// One second of audio: short enough that little is held at once, long
  /// enough that the cost of handing a Block over is negligible.
  private static var blockLength: Int { Block.sampleRate }

  /// The silence the model needs after the last word in order to emit it:
  /// 1.5 s, per the model's card.
  private static var trailingSilenceLength: Int { Block.sampleRate * 3 / 2 }

  private let recognizer: R

  /// Whether a Transcription is running, kept behind a lock because the
  /// actor itself cannot answer until that Transcription has ended.
  private let running = OSAllocatedUnfairLock(initialState: false)

  /// Whether a Transcription is running at this moment, whoever asked for it.
  ///
  /// It is answered at once, for a caller that would rather turn a Recording
  /// away than have it wait. It promises nothing about the next moment.
  public nonisolated var isTranscribing: Bool { running.withLock { $0 } }

  /// Create a transcriber that recognizes speech with `recognizer`.
  public init(recognizer: R) {
    self.recognizer = recognizer
  }

  /// Return once no Transcription is running.
  ///
  /// It is for a caller that has something to settle just before it starts a
  /// Transcription. It reserves nothing: another may start in between, and is
  /// then waited for as usual.
  public func waitUntilFree() {
    // Being given a turn on this actor is all the waiting there is to do.
  }

  /// Run one Transcription and return the Transcript of `recording`.
  ///
  /// `progress` receives the fraction of the Recording processed, from 0 to
  /// 1, each time another Block of it has been recognized. It is called on
  /// this actor, not where the Transcription was requested.
  ///
  /// A Transcription already running is waited for first. Cancelling the
  /// task that requested the Transcription stops it within one Block, or
  /// before it starts if it is still waiting, and whatever was recognized
  /// by then is discarded.
  ///
  /// - Throws: `CancellationError` when the Transcription is cancelled;
  ///   another error when the Recording cannot be read as audio, or the
  ///   recognizer cannot start.
  public func transcribe(
    _ recording: URL, progress: @Sendable (Double) -> Void = { _ in }
  ) throws -> Transcript {
    try run(recording) { fraction, _ in progress(fraction) }
  }

  /// Run one Transcription as `transcribe(_:progress:)` does, and return the
  /// same Transcript, letting the text be followed as it is recognized.
  ///
  /// `follow` receives the text so far, with the fraction of the Recording
  /// processed, each time another Block has been recognized. It is called on
  /// this actor and the Transcription waits for it to return, so it should
  /// only pass the update on.
  ///
  /// - Throws: whatever `transcribe(_:progress:)` does.
  public func transcribe(
    _ recording: URL, following follow: @Sendable (TranscriptionUpdate) -> Void
  ) throws -> Transcript {
    try run(recording) { fraction, stream in
      follow(TranscriptionUpdate(fraction: fraction, text: stream.liveText))
    }
  }

  /// Run one Transcription, calling `report` after each Block of the
  /// Recording with the fraction processed and the stream that heard it.
  private func run(
    _ recording: URL, reporting report: (Double, R.Stream) -> Void
  ) throws -> Transcript {
    try Task.checkCancellation()
    running.withLock { $0 = true }
    defer { running.withLock { $0 = false } }

    let reader = try BlockReader(recording: recording, blockLength: Self.blockLength)
    var stream = try recognizer.makeStream()

    var sampleCount = 0
    while let block = try reader.nextBlock() {
      try Task.checkCancellation()
      stream.accept(block)
      report(reader.fractionRead, stream)
      sampleCount += block.samples.count
    }
    for length in Self.blockLengths(covering: Self.trailingSilenceLength) {
      try Task.checkCancellation()
      stream.accept(Block(samples: [Float](repeating: 0, count: length)))
    }
    try Task.checkCancellation()

    // A recognizer times a token some way after the sound it stands for, and
    // may only emit closing punctuation once it hears the silence fed above,
    // so its times can overshoot the audio that the Recording really holds.
    let duration = TimeInterval(sampleCount) / TimeInterval(Block.sampleRate)
    return Transcript(
      segments: stream.finish().map { segment in
        Segment(
          start: min(segment.start, duration), end: min(segment.end, duration),
          text: segment.text)
      })
  }

  /// Split `length` samples into full Blocks and a final short one, so that
  /// silence reaches the recognizer in the same form as the Recording does.
  private static func blockLengths(covering length: Int) -> [Int] {
    let full = [Int](repeating: blockLength, count: length / blockLength)
    let rest = length % blockLength
    return rest > 0 ? full + [rest] : full
  }
}
