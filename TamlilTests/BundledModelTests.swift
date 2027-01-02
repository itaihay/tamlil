import Foundation
import Testing

@testable import Tamlil
import TamlilCore
import TamlilEngine

/// Specify that the app as built carries a speech model the engine accepts.
///
/// These tests need the model files: run `scripts/fetch-model.sh` first.
@Suite struct BundledModelTests {
  /// Guard the whole chain from the fetch script to the app bundle.
  @Test func loadsTheModelBundledIntoTheApp() throws {
    _ = try SpeechModel.bundled()
  }

  /// Guard the identity saved with every Transcript against drifting from the
  /// model that ships, which would file Transcripts under the wrong one.
  @Test func isIdentifiedAsTheModelThatTheFetchScriptObtains() throws {
    #expect(ModelID.bundled.repository == (try FetchScript.setting("REPOSITORY")))
    #expect(ModelID.bundled.commit == (try FetchScript.setting("REVISION")))
    #expect(try FetchScript.text().contains("  encoder.\(ModelID.bundled.variant).onnx"))
  }

  /// Guard the same two things for the speaker models: that the files are those the engine asks
  /// for, and that a Labelling is kept under the models that made it.
  @Test func identifiesTheSpeakerModelsThatTheFetchScriptObtains() throws {
    let models = SpeakerModels.bundled
    let script = try FetchScript.text()
    #expect(models.segmentation.repository == (try FetchScript.setting("SEGMENTATION_REPOSITORY")))
    #expect(models.segmentation.commit == (try FetchScript.setting("SEGMENTATION_REVISION")))
    #expect(
      script.contains(
        "  \(ModelFile.speakerSegmentation.rawValue)  "
          + "${SEGMENTATION}/model.\(models.segmentation.variant).onnx"))
    #expect(models.embedding.repository == (try FetchScript.setting("EMBEDDING_REPOSITORY")))
    #expect(models.embedding.commit == (try FetchScript.setting("EMBEDDING_REVISION")))
    #expect(
      script.contains(
        "  \(ModelFile.speakerEmbedding.rawValue)  ${EMBEDDING}/\(models.embedding.variant).onnx"))
  }
}
