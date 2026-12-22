import Foundation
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
