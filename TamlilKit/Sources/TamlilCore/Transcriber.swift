import Foundation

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

  /// Declare the audio complete and return all the text recognized in it.
  ///
  /// Nothing may be asked of the stream afterwards.
  mutating func finish() -> String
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

  /// Create a transcriber that recognizes speech with `recognizer`.
  public init(recognizer: R) {
    self.recognizer = recognizer
  }

  /// Run one Transcription and return the text of `recording`.
  ///
  /// `progress` receives the fraction of the Recording processed, from 0 to
  /// 1, each time another Block of it has been recognized. It is called on
  /// this actor, not where the Transcription was requested.
  ///
  /// A Transcription already running is waited for first. Cancelling the
  /// task that requested the Transcription stops it within one Block, or
  /// before it starts if it is still waiting, and whatever text was
  /// recognized by then is discarded.
  ///
  /// - Throws: `CancellationError` when the Transcription is cancelled;
  ///   another error when the Recording cannot be read as audio, or the
  ///   recognizer cannot start.
  public func transcribe(
    _ recording: URL, progress: @Sendable (Double) -> Void = { _ in }
  ) throws -> String {
    try Task.checkCancellation()
    let reader = try BlockReader(recording: recording, blockLength: Self.blockLength)
    var stream = try recognizer.makeStream()

    while let block = try reader.nextBlock() {
      try Task.checkCancellation()
      stream.accept(block)
      progress(reader.fractionRead)
    }
    for length in Self.blockLengths(covering: Self.trailingSilenceLength) {
      try Task.checkCancellation()
      stream.accept(Block(samples: [Float](repeating: 0, count: length)))
    }
    try Task.checkCancellation()
    return stream.finish()
  }

  /// Split `length` samples into full Blocks and a final short one, so that
  /// silence reaches the recognizer in the same form as the Recording does.
  private static func blockLengths(covering length: Int) -> [Int] {
    let full = [Int](repeating: blockLength, count: length / blockLength)
    let rest = length % blockLength
    return rest > 0 ? full + [rest] : full
  }
}
