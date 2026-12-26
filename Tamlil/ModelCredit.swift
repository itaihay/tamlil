import Foundation

/// Credit the work a model is built from, as its licence requires.
struct ModelCredit {
  /// The model's name, after that of its authors.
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

  /// The credit for the model that is downloaded to write Summaries, `PinnedModel.summary`.
  static let summaryModel = ModelCredit(
    name: "ivrit-ai zipformer2-66m-streaming-he", licence: "CC-BY-4.0",
    page: URL(string: "https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he")!
  )

  /// The whole credit in one line, naming the model and its licence.
  var notice: String { "Speech model: \(name), \(licence)" }
}
