#if os(iOS)
import Foundation
import TamlilCore

/// Hold a speech model, loaded and ready to recognize speech, whichever engine runs it.
///
/// Holding one is the proof that the model's files are usable; everything that recognizes
/// speech starts from one. The model is in memory for as long as it or a stream of it is held.
public struct SpeechModel: Recognizer, Sendable {
  /// Why a directory could not be turned into a speech model.
  public enum LoadError: Error, Equatable {
    /// A file the model consists of is absent from the directory.
    case missingFile(String)
    /// Every file is present, but the engine refused them.
    case rejected
  }

  private let recognizer: any Recognizer & Sendable

  /// Load the streaming model whose files are in `directory`, which sherpa-onnx runs.
  ///
  /// - Throws: `LoadError` when the files are missing or unusable.
  public init(directory: URL) throws {
    recognizer = try StreamingModel(directory: directory)
  }

  /// Load the Whisper model in the file `weights`, which whisper.cpp runs, with the model in
  /// `voices` that tells it where somebody speaks. `mayUseGPU` tells whether the app is where
  /// the system lets it use the GPU, and is called from anywhere.
  ///
  /// - Throws: `TranscriptionFailure.modelFailed` when a file is missing or unusable, or when
  ///   there is too little memory.
  public init(weights: URL, voices: URL, mayUseGPU: @escaping @Sendable () -> Bool) throws {
    recognizer = try WhisperModel(weights: weights, voices: voices, mayUseGPU: mayUseGPU)
  }

  /// Start recognizing one Recording with this model, helped to hear `words`, which is no help to
  /// the Whisper model.
  public func makeStream(helpedBy words: [String]) throws -> SpeechStream {
    SpeechStream(stream: try recognizer.makeStream(helpedBy: words))
  }
}

/// Recognize the speech of one Recording with a speech model.
///
/// A stream is not `Sendable`: one Transcription owns it from start to end.
public struct SpeechStream: RecognizerStream {
  fileprivate var stream: any RecognizerStream

  public var unheard: Int { stream.unheard }

  public var liveText: LiveText { stream.liveText }

  public mutating func accept(_ block: Block, advance: (Int) -> Void) throws {
    try stream.accept(block, advance: advance)
  }

  public mutating func finish(advance: (Int) -> Void) throws -> [Segment] {
    try stream.finish(advance: advance)
  }
}
#endif
