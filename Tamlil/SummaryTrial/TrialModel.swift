import CryptoKit
import Foundation
import Observation
import TamlilCore

/// A model that can be tried on the phone (#92).
enum TrialModel: String, CaseIterable, Codable, Identifiable {
  case e4b = "Gemma 4 E4B"
  case e2b = "Gemma 4 E2B"

  var id: Self { self }

  /// Which model it is. `scripts/compare-summaries.py` pins the same ones.
  var modelID: ModelID {
    switch self {
    case .e4b:
      ModelID(
        repository: "unsloth/gemma-4-E4B-it-qat-GGUF",
        commit: "8c5a9e4fd5482e2be20fe0bf013b4c262a8f4265", variant: "UD-Q4_K_XL")
    case .e2b:
      ModelID(
        repository: "unsloth/gemma-4-E2B-it-qat-GGUF",
        commit: "66a399f68ddd113b06dff02fca9523e55465d11d", variant: "UD-Q4_K_XL")
    }
  }

  var fileName: String {
    switch self {
    case .e4b: "gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf"
    case .e2b: "gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf"
    }
  }

  var checksum: String {
    switch self {
    case .e4b: "df0fd4ee07072c607c29a0a1cb4f98918426cca12f45a2776bdd6ee6d09a4de3"
    case .e2b: "e531007218dfab990486a5de7676a6932d6ea8dea233d1f698d7c21cf8a16889"
    }
  }

  /// How large its file is, in words.
  var size: String {
    switch self {
    case .e4b: "4.22 GB"
    case .e2b: "2.61 GB"
    }
  }

  var source: URL {
    URL(
      string: "https://huggingface.co/\(modelID.repository)/resolve/\(modelID.commit)/\(fileName)")!
  }

  /// Where its file is kept.
  var file: URL { Self.folder.appending(path: fileName) }

  static let folder = URL.applicationSupportDirectory.appending(path: "SummaryTrial")
}

/// Fetch the models that are tried, and say how far each is.
@MainActor
@Observable
final class TrialDownloads {
  enum Stage: Equatable {
    case missing
    case downloading(Double)
    case checking
    case ready
    case failed(String)

    var isUnderway: Bool {
      switch self {
      case .downloading, .checking: true
      case .missing, .ready, .failed: false
      }
    }
  }

  /// Kept for as long as the app runs, so that closing the screen stops no download.
  static let shared = TrialDownloads()

  private(set) var stages: [TrialModel: Stage] = [:]

  /// What is needed to go on with a download that was cut off.
  @ObservationIgnored private var resumeData: [TrialModel: Data] = [:]

  private init() {
    for model in TrialModel.allCases {
      let isThere = FileManager.default.fileExists(atPath: model.file.path)
      stages[model] = isThere ? .ready : .missing
    }
  }

  func fetch(_ model: TrialModel) {
    guard stages[model]?.isUnderway != true else { return }
    stages[model] = .downloading(0)
    Task {
      do {
        try FileManager.default.createDirectory(
          at: TrialModel.folder, withIntermediateDirectories: true)
        let partial = TrialModel.folder.appending(path: model.fileName + ".partial")
        try await FileDownload(to: partial) { fraction in
          Task { @MainActor in
            if case .downloading = self.stages[model] { self.stages[model] = .downloading(fraction) }
          }
        }
        .run(from: model.source, resuming: resumeData[model])
        resumeData[model] = nil
        stages[model] = .checking
        guard try await Self.checksum(of: partial) == model.checksum else {
          try FileManager.default.removeItem(at: partial)
          stages[model] = .failed("The file was damaged on the way. Try again.")
          return
        }
        try FileManager.default.moveItem(at: partial, to: model.file)
        var file = model.file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
        stages[model] = .ready
      } catch {
        let resumeData = (error as? URLError)?.downloadTaskResumeData
        self.resumeData[model] = resumeData
        stages[model] = .failed(error.localizedDescription)
      }
    }
  }

  func delete(_ model: TrialModel) {
    try? FileManager.default.removeItem(at: model.file)
    stages[model] = .missing
  }

  @concurrent private static func checksum(of file: URL) async throws -> String {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    var hash = SHA256()
    // Each piece is let go of before the next, or the whole file would pile up in memory.
    while try autoreleasepool(invoking: {
      guard let piece = try handle.read(upToCount: 4 << 20), !piece.isEmpty else { return false }
      hash.update(data: piece)
      return true
    }) {}
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }
}

/// Download one file over Wi-Fi.
///
/// The conformance to `Sendable` is unchecked because of `continuation`, which is set
/// before the task starts and used once, on the session's own queue.
private final class FileDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
  private let destination: URL
  private let report: @Sendable (Double) -> Void
  private var continuation: CheckedContinuation<Void, any Error>?

  /// Why the file that arrived could not be kept.
  private var failure: (any Error)?

  init(to destination: URL, report: @escaping @Sendable (Double) -> Void) {
    self.destination = destination
    self.report = report
  }

  func run(from source: URL, resuming data: Data?) async throws {
    let options = URLSessionConfiguration.default
    options.allowsExpensiveNetworkAccess = false
    let session = URLSession(configuration: options, delegate: self, delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    try await withCheckedThrowingContinuation { continuation in
      self.continuation = continuation
      let task =
        data.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: source)
      task.resume()
    }
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    guard totalBytesExpectedToWrite > 0 else { return }
    report(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    // The file is gone once this returns.
    do {
      if let response = downloadTask.response as? HTTPURLResponse,
        !(200..<300).contains(response.statusCode)
      {
        throw URLError(.badServerResponse)
      }
      try? FileManager.default.removeItem(at: destination)
      try FileManager.default.moveItem(at: location, to: destination)
    } catch {
      failure = error
    }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    if let error = error ?? failure {
      continuation?.resume(throwing: error)
    } else {
      continuation?.resume()
    }
    continuation = nil
  }
}
