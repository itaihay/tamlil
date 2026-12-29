import Foundation
import Testing

import TamlilCore
import TamlilEngine

/// Specify that unusable model files are refused and never crash the app.
@Suite struct SpeechModelTests {
  /// Guard the case of an app built before the model was fetched.
  @Test func refusesADirectoryWithoutModelFiles() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(throws: SpeechModel.LoadError.missingFile("encoder.int8.onnx")) {
      try SpeechModel(directory: directory)
    }
  }

  /// Guard the engine's promise to report unreadable files and not abort.
  @Test func refusesModelFilesThatAreCorrupt() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let names = [
      "encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt", "bpe.vocab",
    ]
    for name in names {
      try Data("not a model".utf8).write(to: directory.appendingPathComponent(name))
    }

    #expect(throws: SpeechModel.LoadError.rejected) {
      try SpeechModel(directory: directory)
    }
  }

  /// Guard the same of the larger model, which another engine runs.
  @Test func refusesALargerModelThatIsMissingOrCorrupt() throws {
    let directory = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let weights = directory.appending(path: "weights.bin")
    let voices = directory.appending(path: "voices.bin")

    #expect(throws: TranscriptionFailure.modelFailed) {
      try SpeechModel(weights: weights, voices: voices, mayUseGPU: { false })
    }
    for file in [weights, voices] { try Data("not a model".utf8).write(to: file) }
    #expect(throws: TranscriptionFailure.modelFailed) {
      try SpeechModel(weights: weights, voices: voices, mayUseGPU: { false })
    }
  }
}

/// Create an empty directory that the caller removes when done.
private func makeTemporaryDirectory() throws -> URL {
  let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  return directory
}
