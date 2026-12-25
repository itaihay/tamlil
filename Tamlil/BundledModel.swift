import Foundation
import TamlilCore
import TamlilEngine

extension SpeechModel {
  /// Load the speech model that was copied into the app at build time.
  ///
  /// The model files are fetched by `scripts/fetch-model.sh` into
  /// `Tamlil/Model`, and the build copies them to the top of the app bundle.
  static func bundled() throws -> SpeechModel {
    try SpeechModel(directory: Bundle.main.resourceURL ?? Bundle.main.bundleURL)
  }
}

extension ModelID {
  /// The identity of the model bundled into the app, under which the Library
  /// keeps the Transcripts it makes.
  ///
  /// It restates what `scripts/fetch-model.sh` pins, so changing the model
  /// there means changing it here; `BundledModelTests` holds the two together.
  static let bundled = ModelID(
    repository: "ivrit-ai/zipformer2-66m-streaming-he",
    commit: "ee769a2a13b887f91572eec349458bfb0fe79e7a",
    variant: "int8")
}
