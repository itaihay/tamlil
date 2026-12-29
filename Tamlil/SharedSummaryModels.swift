import Foundation
import TamlilCore
import TamlilEngine
import UIKit

/// Hold the summary models of the whole process, which are downloaded (ADR 0007).
@MainActor
enum SharedSummaryModels {
  /// The choice between them, which brings nothing to the phone before the app's screen
  /// starts it and the person asks for it.
  static let models = SummaryModels(
    SummaryModelOption.all.map(\.model), in: { directory(for: $0) }, from: NetworkModelSource(),
    scheduler: ContinuedProcessingScheduler.download, freeSpace: { freeSpace() },
    isAtWork: { SharedLine.line.isWriting(with: $0) }
  ) { model in
    LlamaWriter(
      model: model.id, file: weights(in: model.directory),
      templates: SummaryModelOption.option(for: model.id).templates,
      mayUseGPU: { UIApplication.shared.applicationState != .background })
  }

  /// Where all of them are, and the larger speech model beside them. They can be downloaded again, so the phone's backup need not
  /// carry them.
  static let root = {
    var root = URL.applicationSupportDirectory.appending(path: "Models")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? root.setResourceValues(values)
    return root
  }()

  /// Return the folder of `model`, which is its own, for another to be kept beside it.
  private static func directory(for model: PinnedModel) -> URL {
    root.appending(path: SummaryModelOption.option(for: model.id).name)
  }

  /// How much room there is on the phone, if that is known.
  nonisolated static func freeSpace() -> Int64? {
    try? URL.applicationSupportDirectory
      .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      .volumeAvailableCapacityForImportantUsage
  }

  /// Return the file that llama.cpp loads, by its kind and not its name, which may have been
  /// another in the version that is on the phone.
  private static func weights(in directory: URL) -> URL {
    let files = try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil)
    return files?.first { $0.pathExtension == "gguf" }
      ?? directory.appending(path: "missing.gguf")
  }
}
