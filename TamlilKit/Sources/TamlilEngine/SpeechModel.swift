#if os(iOS)
import Foundation
internal import SherpaOnnxC
import TamlilCore

/// Hold the speech model, loaded and ready to recognize speech.
///
/// Holding an instance is the proof that the model files in a directory are
/// usable; everything that recognizes speech starts from one.
///
/// The conformance to `Sendable` is unchecked because the engine's handle is
/// an opaque pointer. It holds because the handle is created and destroyed
/// here, and every other use of it, by the streams this model starts, is
/// made while holding `decoding`.
public final class SpeechModel: @unchecked Sendable {
  /// Why a directory could not be turned into a speech model.
  public enum LoadError: Error, Equatable {
    /// A file the model consists of is absent from the directory.
    case missingFile(String)
    /// Every file is present, but the engine refused them.
    case rejected
  }

  private static let encoder = "encoder.int8.onnx"
  private static let decoder = "decoder.int8.onnx"
  private static let joiner = "joiner.int8.onnx"
  private static let tokens = "tokens.txt"

  fileprivate let recognizer: OpaquePointer

  /// Serialize every use of `recognizer` by this model's streams, since the
  /// engine does not promise that streams may decode concurrently.
  fileprivate let decoding = NSLock()

  /// Load the model whose files are in `directory`.
  ///
  /// - Throws: `LoadError` when the files are missing or unusable.
  public init(directory: URL) throws {
    let names = [Self.encoder, Self.decoder, Self.joiner, Self.tokens]
    for name in names where !FileManager.default.fileExists(atPath: Self.path(name, in: directory)) {
      throw LoadError.missingFile(name)
    }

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
    config.model_config.transducer.encoder = borrow(Self.path(Self.encoder, in: directory))
    config.model_config.transducer.decoder = borrow(Self.path(Self.decoder, in: directory))
    config.model_config.transducer.joiner = borrow(Self.path(Self.joiner, in: directory))
    config.model_config.tokens = borrow(Self.path(Self.tokens, in: directory))
    config.model_config.provider = borrow("cpu")
    config.decoding_method = borrow("greedy_search")
    // The pause thresholds are left at zero, which the engine reads as its
    // defaults: 1.2 s of silence after speech, 2.4 s of silence alone, or
    // 20 s of speech without a pause.
    config.enable_endpoint = 1

    guard let recognizer = SherpaOnnxCreateOnlineRecognizer(&config) else {
      throw LoadError.rejected
    }
    self.recognizer = recognizer
  }

  /// Release the engine's recognizer, which Swift does not manage.
  deinit {
    SherpaOnnxDestroyOnlineRecognizer(recognizer)
  }

  /// Locate a model file for the engine, which takes paths and not URLs.
  private static func path(_ name: String, in directory: URL) -> String {
    directory.appendingPathComponent(name).path
  }
}

extension SpeechModel: Recognizer {
  /// The engine refused to start a stream on a loaded model.
  public struct StreamError: Error {}

  /// Start recognizing one Recording with this model.
  public func makeStream() throws -> SpeechStream {
    guard let stream = decoding.withLock({ SherpaOnnxCreateOnlineStream(recognizer) }) else {
      throw StreamError()
    }
    return SpeechStream(model: self, stream: stream)
  }
}

/// Recognize the speech of one Recording with the speech model.
///
/// A stream is not `Sendable`: one Transcription owns it from start to end.
public final class SpeechStream: RecognizerStream {
  /// Kept so that the model outlives every stream decoding through it.
  private let model: SpeechModel
  private let stream: OpaquePointer

  /// The Segments ended so far, in the order spoken.
  private var segments: [Segment] = []

  /// Wrap a stream that the engine created on `model`.
  fileprivate init(model: SpeechModel, stream: OpaquePointer) {
    self.model = model
    self.stream = stream
  }

  /// Release the engine's stream, which Swift does not manage.
  deinit {
    model.decoding.withLock { SherpaOnnxDestroyOnlineStream(stream) }
  }

  /// Take in the next Block and decode as much speech as it completes, so
  /// that undecoded audio never accumulates inside the engine, ending a
  /// Segment wherever the engine finds that the speech paused.
  public func accept(_ block: Block) {
    model.decoding.withLock {
      SherpaOnnxOnlineStreamAcceptWaveform(
        stream, Int32(Block.sampleRate), block.samples, Int32(block.samples.count))
      decodeWhatIsReady()
    }
  }

  /// The Segments ended so far, and the speech no pause has ended yet.
  public var liveText: LiveText {
    model.decoding.withLock {
      LiveText(segments: segments, unfinished: speechSinceLastPause())
    }
  }

  /// Declare the audio complete and return every Segment recognized in it,
  /// the last being whatever speech no pause had ended yet.
  public func finish() -> [Segment] {
    model.decoding.withLock {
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
    while SherpaOnnxIsOnlineStreamReady(model.recognizer, stream) == 1 {
      SherpaOnnxDecodeOnlineStream(model.recognizer, stream)
      // Asked after every step and not once per Block: speech that resumes
      // later in the same Block would otherwise hide the pause before it.
      if SherpaOnnxOnlineStreamIsEndpoint(model.recognizer, stream) == 1 {
        endSegment()
        SherpaOnnxOnlineStreamReset(model.recognizer, stream)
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
    guard let json = SherpaOnnxGetOnlineStreamResultAsJson(model.recognizer, stream) else {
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
