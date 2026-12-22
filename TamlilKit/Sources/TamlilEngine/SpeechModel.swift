#if os(iOS)
import Foundation
internal import SherpaOnnxC

/// Hold the speech model, loaded and ready to recognize speech.
///
/// Holding an instance is the proof that the model files in a directory are
/// usable; everything that recognizes speech starts from one.
///
/// The conformance to `Sendable` is unchecked because the engine's handle is
/// an opaque pointer. It holds for as long as the handle is only created and
/// destroyed here; anything added that decodes through it must bring its own
/// argument for being safe across threads.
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

  private let recognizer: OpaquePointer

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
#endif
