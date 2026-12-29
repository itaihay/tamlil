import Foundation

/// Turn streamed speech into text.
///
/// This is the seam between the Transcription logic and the speech engine:
/// the engine target supplies the real recognizer, and tests a scripted one.
public protocol Recognizer {
  associatedtype Stream: RecognizerStream

  /// Start recognizing one Recording, independently of any other stream, helped to hear `words`,
  /// each a word or a phrase. A recognizer that they are no help to may ignore them.
  func makeStream(helpedBy words: [String]) throws -> Stream
}

/// Recognize the speech of one Recording, fed in order from start to end.
public protocol RecognizerStream {
  /// How many samples it has taken in and not recognized anything in yet. A recognizer that
  /// hears a longer stretch at once has some for most of the time.
  var unheard: Int { get }

  /// Take in the next Block of the Recording, and recognize what can be recognized by now.
  ///
  /// If that takes long, `advance` is told now and then how many samples are `unheard` by
  /// then, before this returns.
  ///
  /// - Throws: `CancellationError` when it stopped because the task was cancelled; another
  ///   error when it cannot go on.
  mutating func accept(_ block: Block, advance: (Int) -> Void) throws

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
  /// Nothing may be asked of the stream afterwards. `advance` is told what
  /// `accept(_:advance:)` tells it, and this throws what that does.
  mutating func finish(advance: (Int) -> Void) throws -> [Segment]
}

/// Feed a Recording to a recognizer, Block by Block.
///
/// The app reaches it only through the `Line`, which decides what runs when.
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

  /// Create a transcriber that recognizes speech with `recognizer`, which it holds on to for
  /// as long as it is there itself.
  public init(recognizer: R) {
    self.recognizer = recognizer
  }

  /// Run one Transcription, helped by `words`, and return the Transcript of `recording`.
  ///
  /// `progress` receives the fraction of the Recording processed, from 0 to
  /// 1, each time another Block of it has been recognized. It is called on
  /// this actor, not where the Transcription was requested.
  ///
  /// Cancelling the task that requested the Transcription stops it within one
  /// Block, and whatever was recognized by then is discarded.
  ///
  /// - Throws: `CancellationError` when the Transcription is cancelled;
  ///   another error when the Recording cannot be read as audio, or the
  ///   recognizer cannot start.
  public func transcribe(
    _ recording: URL, helpedBy words: [String] = [],
    progress: @Sendable (Double) -> Void = { _ in }
  ) throws -> Transcript {
    try Self.run(recording, with: recognizer, helpedBy: words) { fraction, _ in progress(fraction) }
  }

  /// Run one Transcription as `transcribe(_:helpedBy:progress:)` does, and return the
  /// same Transcript, letting the text be followed as it is recognized.
  ///
  /// `follow` receives the text so far, with the fraction of the Recording
  /// processed, each time another Block has been recognized. It is called on
  /// this actor and the Transcription waits for it to return, so it should
  /// only pass the update on.
  ///
  /// - Throws: whatever `transcribe(_:helpedBy:progress:)` does.
  public func transcribe(
    _ recording: URL, helpedBy words: [String] = [],
    following follow: @Sendable (TranscriptionUpdate) -> Void
  ) throws -> Transcript {
    var text = LiveText()
    return try Self.run(recording, with: recognizer, helpedBy: words) { fraction, stream in
      if let stream { text = stream.liveText }
      follow(TranscriptionUpdate(fraction: fraction, text: text))
    }
  }

  /// Run one Transcription, calling `report` after each Block of the
  /// Recording with the fraction processed and the stream that heard it. While
  /// that is still busy with a Block, `report` is given the fraction alone.
  ///
  /// It belongs to no actor, so that the stream may call back into it, and does its work on
  /// the one that calls it.
  private static func run(
    _ recording: URL, with recognizer: R, helpedBy words: [String],
    reporting report: (Double, R.Stream?) -> Void
  ) throws -> Transcript {
    try Task.checkCancellation()
    let reader = try BlockReader(recording: recording, blockLength: blockLength)
    var stream = try recognizer.makeStream(helpedBy: words)

    var sampleCount = 0
    var fractionRead = 0.0
    var furthest = 0.0
    /// Return how much of the Recording is processed when `unheard` samples are not.
    func fraction(unheard: Int) -> Double {
      guard sampleCount > 0 else { return 0 }
      let heard = max(0, 1 - Double(unheard) / Double(sampleCount))
      // It never goes back, also when a stretch has to be heard again.
      furthest = max(furthest, fractionRead * heard)
      return furthest
    }
    while let block = try reader.nextBlock() {
      try Task.checkCancellation()
      sampleCount += block.samples.count
      fractionRead = reader.fractionRead
      try stream.accept(block) { report(fraction(unheard: $0), nil) }
      report(fraction(unheard: stream.unheard), stream)
    }
    for length in blockLengths(covering: trailingSilenceLength) {
      try Task.checkCancellation()
      try stream.accept(Block(samples: [Float](repeating: 0, count: length))) {
        report(fraction(unheard: $0), nil)
      }
    }
    try Task.checkCancellation()
    let segments = try stream.finish { report(fraction(unheard: $0), nil) }

    // A recognizer times a token some way after the sound it stands for, and
    // may only emit closing punctuation once it hears the silence fed above,
    // so its times can overshoot the audio that the Recording really holds.
    let duration = TimeInterval(sampleCount) / TimeInterval(Block.sampleRate)
    return Transcript(segments: segments.map { $0.ending(by: duration) })
  }

  /// Split `length` samples into full Blocks and a final short one, so that
  /// silence reaches the recognizer in the same form as the Recording does.
  private static func blockLengths(covering length: Int) -> [Int] {
    let full = [Int](repeating: blockLength, count: length / blockLength)
    let rest = length % blockLength
    return rest > 0 ? full + [rest] : full
  }
}
