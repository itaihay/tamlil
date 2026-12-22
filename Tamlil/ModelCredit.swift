import Foundation

/// Credit the work a speech model is built from, as its licence requires.
struct ModelCredit {
  /// The notice shown to a person, naming the model and its licence.
  let notice: String

  /// The model's own page, where its licence and authors are set out in full.
  let page: URL

  /// The credit for the model bundled into the app by `scripts/fetch-model.sh`.
  ///
  /// Both values restate what that script fetches, so changing the model
  /// there means changing them here; `ModelCreditTests` holds the two
  /// together, and so also catches a URL this literal spells wrongly.
  static let speechModel = ModelCredit(
    notice: "Speech model: ivrit-ai zipformer2-66m-streaming-he, CC-BY-4.0",
    page: URL(string: "https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he")!
  )
}
