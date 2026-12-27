import Foundation
import TamlilCore

/// Describe a model that a person can have Summaries written with, as chosen in #92.
struct SummaryModelOption {
  /// What the person knows it by. Its folder on the phone is called that too, so it stays.
  let name: String

  /// What it is better at than the others.
  let strength: String

  /// The exact files that are downloaded.
  let model: PinnedModel

  let credit: ModelCredit

  /// What it writes by.
  let templates: SummaryTemplates

  /// All there are, the default first.
  static let all = [e4B, e2B]

  static let e4B = SummaryModelOption(
    name: "Gemma 4 E4B", strength: "Writes better summaries",
    model: PinnedModel(
      id: ModelID(
        repository: "unsloth/gemma-4-E4B-it-qat-GGUF",
        commit: "8c5a9e4fd5482e2be20fe0bf013b4c262a8f4265", variant: "UD-Q4_K_XL"),
      files: [
        PinnedModel.File(
          path: "gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf", size: 4_215_695_776,
          sha256: "df0fd4ee07072c607c29a0a1cb4f98918426cca12f45a2776bdd6ee6d09a4de3")
      ]),
    credit: ModelCredit(
      name: "unsloth gemma-4-E4B-it-qat-GGUF", licence: "Apache 2.0",
      page: URL(string: "https://huggingface.co/unsloth/gemma-4-E4B-it-qat-GGUF")!),
    templates: .standard)

  static let e2B = SummaryModelOption(
    name: "Gemma 4 E2B", strength: "Smaller and faster",
    model: PinnedModel(
      id: ModelID(
        repository: "unsloth/gemma-4-E2B-it-qat-GGUF",
        commit: "66a399f68ddd113b06dff02fca9523e55465d11d", variant: "UD-Q4_K_XL"),
      files: [
        PinnedModel.File(
          path: "gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf", size: 2_620_370_976,
          sha256: "e531007218dfab990486a5de7676a6932d6ea8dea233d1f698d7c21cf8a16889")
      ]),
    credit: ModelCredit(
      name: "unsloth gemma-4-E2B-it-qat-GGUF", licence: "Apache 2.0",
      page: URL(string: "https://huggingface.co/unsloth/gemma-4-E2B-it-qat-GGUF")!),
    templates: .short)

  /// Return the one that `model` is a version of, or the default if it is of none, which only
  /// a model that is no longer offered could be.
  static func option(for model: ModelID) -> SummaryModelOption {
    all.first { $0.model.id.repository == model.repository } ?? all[0]
  }
}
