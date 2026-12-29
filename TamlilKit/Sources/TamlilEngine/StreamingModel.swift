#if os(iOS)
import Foundation
internal import SherpaOnnxC
import TamlilCore
import os

/// Hold the streaming speech model that is part of the app, loaded and ready to recognize speech.
///
/// Holding an instance is the proof that the model files in a directory are
/// usable; everything that recognizes speech starts from one.
///
/// How speech is searched for belongs to an engine and not to a stream, so there is a second engine
/// for the streams that words help. It takes the same memory again, and is there only as long as
/// one of them is.
final class StreamingModel: Sendable {
  private static let encoder = "encoder.int8.onnx"
  private static let decoder = "decoder.int8.onnx"
  private static let joiner = "joiner.int8.onnx"
  private static let tokens = "tokens.txt"

  /// The pieces that the model writes words in, each with how likely it is, by which words that
  /// help are taken apart. `scripts/fetch-model.sh` makes it from `bpe.model`.
  private static let vocabulary = "bpe.vocab"

  /// How much more likely each piece of a word that helps becomes. At 3 the names in our Recordings
  /// came out right while words that were not said changed next to nothing.
  private static let wordScore: Float = 3

  /// How many readings of the speech are followed at once where words help.
  private static let pathCount: Int32 = 16

  private let directory: URL

  /// What recognizes speech without the help of words, as fast as it can be.
  private let engine: StreamingEngine

  /// The letters and marks that the model writes.
  private let alphabet: Set<Unicode.Scalar>

  /// What recognizes speech with the help of words, while anything does.
  private let helped = OSAllocatedUnfairLock<WeakEngine>(initialState: WeakEngine())

  private struct WeakEngine: Sendable {
    weak var engine: StreamingEngine?
  }

  /// Load the model whose files are in `directory`.
  ///
  /// - Throws: `SpeechModel.LoadError` when the files are missing or unusable.
  init(directory: URL) throws {
    let names = [Self.encoder, Self.decoder, Self.joiner, Self.tokens, Self.vocabulary]
    for name in names where !FileManager.default.fileExists(atPath: Self.path(name, in: directory)) {
      throw SpeechModel.LoadError.missingFile(name)
    }
    guard
      let vocabulary = try? String(
        contentsOf: directory.appendingPathComponent(Self.vocabulary), encoding: .utf8)
    else { throw SpeechModel.LoadError.rejected }
    self.directory = directory
    // A piece of one letter is what any word can be made of.
    alphabet = Set(
      vocabulary.split(separator: "\n").compactMap { line in
        let piece = line.prefix { $0 != "\t" }.unicodeScalars
        return piece.count == 1 ? piece.first : nil
      })
    engine = try Self.makeEngine(in: directory, helpedByWords: false)
  }

  private static func makeEngine(
    in directory: URL, helpedByWords: Bool
  ) throws -> StreamingEngine {
    // The configuration borrows its strings, so they are kept alive as C
    // strings until the recognizer has been created.
    var owned: [UnsafeMutablePointer<CChar>] = []
    defer { owned.forEach { free($0) } }
    /// Lend `string` to the configuration for the duration of this call.
    func borrow(_ string: String) -> UnsafePointer<CChar> {
      let copy = strdup(string)!
      owned.append(copy)
      return UnsafePointer(copy)
    }

    var config = SherpaOnnxOnlineRecognizerConfig()
    config.feat_config.sample_rate = 16_000
    config.feat_config.feature_dim = 80
    config.model_config.transducer.encoder = borrow(path(encoder, in: directory))
    config.model_config.transducer.decoder = borrow(path(decoder, in: directory))
    config.model_config.transducer.joiner = borrow(path(joiner, in: directory))
    config.model_config.tokens = borrow(path(tokens, in: directory))
    config.model_config.provider = borrow("cpu")
    if helpedByWords {
      // The only search that words can help.
      config.decoding_method = borrow("modified_beam_search")
      config.max_active_paths = pathCount
      config.hotwords_score = wordScore
      config.model_config.modeling_unit = borrow("bpe")
      config.model_config.bpe_vocab = borrow(path(vocabulary, in: directory))
    } else {
      config.decoding_method = borrow("greedy_search")
    }
    // The pause thresholds are left at zero, which the engine reads as its
    // defaults: 1.2 s of silence after speech, 2.4 s of silence alone, or
    // 20 s of speech without a pause.
    config.enable_endpoint = 1

    guard let recognizer = SherpaOnnxCreateOnlineRecognizer(&config) else {
      throw SpeechModel.LoadError.rejected
    }
    return StreamingEngine(recognizer)
  }

  /// Return the engine for streams that words help, loading it unless one is in use.
  ///
  /// - Throws: `TranscriptionFailure.modelFailed` when it cannot be loaded, for which there may be
  ///   too little memory.
  private func helpedEngine() throws -> StreamingEngine {
    try helped.withLock { helped in
      if let engine = helped.engine { return engine }
      guard let engine = try? Self.makeEngine(in: directory, helpedByWords: true) else {
        throw TranscriptionFailure.modelFailed
      }
      helped.engine = engine
      return engine
    }
  }

  /// Locate a model file for the engine, which takes paths and not URLs.
  private static func path(_ name: String, in directory: URL) -> String {
    directory.appendingPathComponent(name).path
  }
}

extension StreamingModel: Recognizer {
  /// The engine refused to start a stream on a loaded model.
  struct StreamError: Error {}

  /// Start recognizing one Recording with this model, helped to hear `words`.
  func makeStream(helpedBy words: [String]) throws -> StreamingStream {
    let forms = WordForms.all(of: words, in: alphabet)
    let engine = try forms.isEmpty ? self.engine : helpedEngine()
    let stream = engine.decoding.withLock {
      forms.isEmpty
        ? SherpaOnnxCreateOnlineStream(engine.recognizer)
        // The engine reads a slash as the end of a word.
        : SherpaOnnxCreateOnlineStreamWithHotwords(
          engine.recognizer, forms.joined(separator: "/"))
    }
    guard let stream else { throw StreamError() }
    return StreamingStream(engine: engine, stream: stream)
  }
}

/// Hold the engine's recognizer, which searches for speech in one way.
///
/// The conformance to `Sendable` is unchecked because the engine's handle is
/// an opaque pointer. It holds because the handle is destroyed here, and every other use of it, to
/// start streams and by those, is made while holding `decoding`.
private final class StreamingEngine: @unchecked Sendable {
  let recognizer: OpaquePointer

  /// Serialize every use of `recognizer`, since the engine does not promise that streams may decode
  /// concurrently.
  let decoding = NSLock()

  init(_ recognizer: OpaquePointer) { self.recognizer = recognizer }

  /// Release the engine's recognizer, which Swift does not manage.
  deinit { SherpaOnnxDestroyOnlineRecognizer(recognizer) }
}

/// Recognize the speech of one Recording with the speech model.
///
/// A stream is not `Sendable`: one Transcription owns it from start to end.
final class StreamingStream: RecognizerStream {
  /// Kept so that it outlives every stream decoding through it.
  private let engine: StreamingEngine
  private let stream: OpaquePointer

  /// It hears each Block at once.
  var unheard: Int { 0 }

  /// The Segments ended so far, in the order spoken.
  private var segments: [Segment] = []

  /// Wrap a stream that the engine created on `engine`.
  fileprivate init(engine: StreamingEngine, stream: OpaquePointer) {
    self.engine = engine
    self.stream = stream
  }

  /// Release the engine's stream, which Swift does not manage.
  deinit {
    engine.decoding.withLock { SherpaOnnxDestroyOnlineStream(stream) }
  }

  /// Take in the next Block and decode as much speech as it completes, so
  /// that undecoded audio never accumulates inside the engine, ending a
  /// Segment wherever the engine finds that the speech paused.
  func accept(_ block: Block, advance: (Int) -> Void) {
    engine.decoding.withLock {
      SherpaOnnxOnlineStreamAcceptWaveform(
        stream, Int32(Block.sampleRate), block.samples, Int32(block.samples.count))
      decodeWhatIsReady()
    }
  }

  /// The Segments ended so far, and the speech no pause has ended yet.
  var liveText: LiveText {
    engine.decoding.withLock {
      LiveText(segments: segments, unfinished: speechSinceLastPause())
    }
  }

  /// Declare the audio complete and return every Segment recognized in it,
  /// the last being whatever speech no pause had ended yet.
  func finish(advance: (Int) -> Void) -> [Segment] {
    engine.decoding.withLock {
      SherpaOnnxOnlineStreamInputFinished(stream)
      decodeWhatIsReady()
      endSegment()
      return segments
    }
  }

  /// Decode until the engine needs more audio, ending a Segment wherever
  /// the engine declares one over: at a pause, or after 20 s of speech
  /// without one. The caller holds the lock.
  private func decodeWhatIsReady() {
    while SherpaOnnxIsOnlineStreamReady(engine.recognizer, stream) == 1 {
      SherpaOnnxDecodeOnlineStream(engine.recognizer, stream)
      // Asked after every step and not once per Block: speech that resumes
      // later in the same Block would otherwise hide the pause before it.
      if SherpaOnnxOnlineStreamIsEndpoint(engine.recognizer, stream) == 1 {
        endSegment()
        SherpaOnnxOnlineStreamReset(engine.recognizer, stream)
      }
    }
  }

  /// Keep what the engine has recognized since the last pause as a Segment,
  /// unless that was silence. The caller holds the lock.
  private func endSegment() {
    if let segment = speechSinceLastPause() { segments.append(segment) }
  }

  /// Read what the engine has recognized since the last pause, or `nil` if
  /// that was silence, without disturbing it. The caller holds the lock.
  private func speechSinceLastPause() -> Segment? {
    // Only the JSON form of the result carries `start_time`, the offset
    // that the engine's token times are counted from after a reset.
    guard let json = SherpaOnnxGetOnlineStreamResultAsJson(engine.recognizer, stream) else {
      return nil
    }
    defer { SherpaOnnxDestroyOnlineStreamResultJson(json) }
    guard
      let speech = try? JSONDecoder().decode(Speech.self, from: Data(String(cString: json).utf8))
    else { return nil }
    return Segment(
      text: speech.text, tokens: speech.tokens, tokenTimes: speech.timestamps,
      offset: speech.start_time)
  }

  /// The fields read from the engine's JSON result, under the engine's names.
  private struct Speech: Decodable {
    let text: String
    let tokens: [String]
    let timestamps: [TimeInterval]
    let start_time: TimeInterval
  }
}
#endif
