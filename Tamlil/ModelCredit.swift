import Foundation

/// Credit the work a model is built from, as its licence requires.
struct ModelCredit {
  /// The model's name, after that of its authors. The About page shows it, with `licence`
  /// below it.
  let name: String

  /// The licence it is under.
  let licence: String

  /// The model's own page, where its licence and authors are set out in full.
  let page: URL

  /// The credit for the model bundled into the app by `scripts/fetch-model.sh`.
  ///
  /// Both values restate what that script fetches, so changing the model
  /// there means changing them here; `ModelCreditTests` holds the two
  /// together, and so also catches a URL this literal spells wrongly.
  static let speechModel = ModelCredit(
    name: "ivrit-ai zipformer2-66m-streaming-he", licence: "CC-BY-4.0",
    page: URL(string: "https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he")!
  )

  /// The credit for the larger speech model, which is downloaded in another format than the
  /// one on this page.
  static let largerSpeechModel = ModelCredit(
    name: "ivrit-ai whisper-large-v3-turbo", licence: "Apache 2.0",
    page: URL(string: "https://huggingface.co/ivrit-ai/whisper-large-v3-turbo")!)

  /// The credit for the model that tells the larger speech model where somebody speaks.
  static let voiceModel = ModelCredit(
    name: "Silero VAD", licence: "MIT, Silero Team",
    page: URL(string: "https://huggingface.co/ggml-org/whisper-vad")!)
}
