import Foundation
import TamlilCore

/// Hold the one summary model of the whole process, which is downloaded (ADR 0007).
@MainActor
enum SharedSummaryModel {
  /// The download, which does nothing before the app's screen starts it and the person asks
  /// for it.
  static let download: ModelDownload = {
    // Each model has a folder of its own, for another to be kept beside it.
    var directory = URL.applicationSupportDirectory.appending(path: "Models/Gemma 4 E4B")
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // It can be downloaded again, so the phone's backup need not carry it.
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? directory.setResourceValues(values)
    let folder = directory
    return ModelDownload(
      .summary, in: folder, from: NetworkModelSource(),
      scheduler: ContinuedProcessingScheduler.download
    ) {
      try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage
    }
  }()
}

extension PinnedModel {
  /// The model that writes Summaries, as chosen in #92.
  static let summary = PinnedModel(
    id: ModelID(
      repository: "unsloth/gemma-4-E4B-it-qat-GGUF",
      commit: "8c5a9e4fd5482e2be20fe0bf013b4c262a8f4265", variant: "UD-Q4_K_XL"),
    files: [
      File(
        path: "gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf", size: 4_215_695_776,
        sha256: "df0fd4ee07072c607c29a0a1cb4f98918426cca12f45a2776bdd6ee6d09a4de3")
    ])
}
