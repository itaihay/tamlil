import Foundation
import TamlilCore

/// Hold the one summary model of the whole process, which is downloaded (ADR 0007), and what
/// writes with it.
@MainActor
enum SharedSummaryModel {
  /// The download, which does nothing before the app's screen starts it. A shortcut that
  /// launches the app never does.
  static let download: ModelDownload = {
    var directory = URL.applicationSupportDirectory.appending(path: "Models")
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // It can be downloaded again, so the phone's backup need not carry it.
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? directory.setResourceValues(values)
    let folder = directory
    return ModelDownload(.summary, in: folder, from: NetworkModelSource()) {
      try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage
    }
  }()

  /// What writes Summaries, or `nil` while there is no model on the phone.
  static var writer: (any SummaryWriter)? { download.downloaded == nil ? nil : standIn }

  /// What writes them until there is a model for it (#93), which only someone building the
  /// app gets to see.
  #if DEBUG
    static let standIn: (any SummaryWriter)? = StandInWriter()
  #else
    static let standIn: (any SummaryWriter)? = nil
  #endif
}

extension PinnedModel {
  /// The model that writes Summaries.
  ///
  /// It is to be picked by comparing its Summaries of real Transcripts (#89). Until then
  /// these are two small files of the speech model, whose sums are those in
  /// `scripts/fetch-model.sh`, for there to be something to download.
  static let summary = PinnedModel(
    id: ModelID(
      repository: ModelID.bundled.repository, commit: ModelID.bundled.commit, variant: "int8"),
    files: [
      File(
        path: "sherpa-onnx/joiner.int8.onnx", size: 1,
        sha256: "1d2c6d8e6dabc5eb52de52e95718e9bdfbffbfe7ead3808fb5ffd74e83bd9cae"),
      File(
        path: "sherpa-onnx/tokens.txt", size: 1,
        sha256: "e4ebb5e72a6aeef47437a55fa2308ebbedb7c51c557de7a89bf965c23ea9af4a"),
    ])
}
