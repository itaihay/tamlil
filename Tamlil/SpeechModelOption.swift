import Foundation
import TamlilCore

/// Describe a model that a person can have Recordings transcribed with.
struct SpeechModelOption {
  /// What the person knows it by.
  let name: String

  /// How it compares to the other.
  let strength: String

  let repository: String

  /// The one that is part of the app, and the default.
  static let builtIn = SpeechModelOption(
    name: "Zipformer", strength: "Fast, part of Tamlil", repository: ModelID.bundled.repository)

  /// The larger one, which is downloaded.
  static let larger = SpeechModelOption(
    name: "Whisper large-v3 turbo", strength: "More accurate but slower",
    repository: largerModel.id.repository)

  /// The exact files of the larger one: its weights, and the small model that tells it where
  /// somebody speaks, as `weights` and `voices` name them.
  static let largerModel = PinnedModel(
    id: ModelID(
      repository: "ivrit-ai/whisper-large-v3-turbo-ggml",
      commit: "2130c78e4a9cb4914cc4df91a1c3031407789705", variant: "f16"),
    files: [
      PinnedModel.File(
        path: weights, size: 1_624_555_275,
        sha256: "c8090411113357097bfafc2b8e228ec1639fa7f5fe4ecb5d054ac0ccef8641b1"),
      PinnedModel.File(
        path: voices, size: 885_098,
        sha256: "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987",
        from: ModelID(
          repository: "ggml-org/whisper-vad",
          commit: "9ffd54a1e1ee413ddf265af9913beaf518d1639b", variant: "v6.2.0")),
    ])

  static let weights = "ggml-model.bin"
  static let voices = "ggml-silero-v6.2.0.bin"

  /// Return what the person knows `model` by, whichever version of it that is.
  static func name(of model: ModelID) -> String {
    [builtIn, larger].first { $0.repository == model.repository }?.name
      ?? String(model.repository.split(separator: "/").last ?? "")
  }
}
