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

extension SherpaSpeakers {
  /// Detect Speakers with the models that were copied into the app at build time, as the speech
  /// model is. They are not loaded before the first Recording needs them.
  static func bundled() -> SherpaSpeakers {
    SherpaSpeakers(
      directory: Bundle.main.resourceURL ?? Bundle.main.bundleURL, models: .bundled)
  }
}

extension SpeakerModels {
  /// The identity of the speaker models bundled into the app, under which the Labellings they
  /// make are kept. It too restates what `scripts/fetch-model.sh` pins.
  ///
  /// They were chosen by #43, provisionally until #44 has tried them on real meetings.
  static let bundled = SpeakerModels(
    segmentation: ModelID(
      repository: "csukuangfj/sherpa-onnx-pyannote-segmentation-3-0",
      commit: "9403a6902bb58e3d5ae8c7e77c3422de279db2e0",
      variant: "int8"),
    embedding: ModelID(
      repository: "csukuangfj/speaker-embedding-models",
      commit: "7829dca2f727a909e19d85983779c16db91a8f98",
      variant: "wespeaker_en_voxceleb_resnet34"))

  /// Say on the page of a Transcript which models made its labels.
  var credit: String {
    // One that is no longer in the app is known only by its identity.
    let names =
      self == .bundled
      ? [ModelCredit.segmentationModel.name, ModelCredit.embeddingModel.name]
      : [segmentation, embedding].map { "\($0.repository) \($0.variant)" }
    return "Speakers detected with \(names.joined(separator: " and "))"
  }
}
