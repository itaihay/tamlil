import Testing

@testable import Tamlil
import TamlilEngine

/// Specify that the app as built carries a speech model the engine accepts.
///
/// These tests need the model files: run `scripts/fetch-model.sh` first.
@Suite struct BundledModelTests {
  /// Guard the whole chain from the fetch script to the app bundle.
  @Test func loadsTheModelBundledIntoTheApp() throws {
    _ = try SpeechModel.bundled()
  }
}
