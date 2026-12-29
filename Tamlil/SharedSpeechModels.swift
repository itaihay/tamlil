import Foundation
import TamlilCore
import TamlilEngine

/// Hold the choice of a speech model for the whole process, and the one that is downloaded
/// (ADR 0008).
@MainActor
enum SharedSpeechModels {
  /// The choice, which brings nothing to the phone before the app's screen starts it and the
  /// person asks for it.
  static let models = SpeechModels(
    builtIn: .bundled, larger: SpeechModelOption.largerModel,
    in: SharedSummaryModels.root.appending(path: SpeechModelOption.larger.name),
    from: NetworkModelSource(), scheduler: ContinuedProcessingScheduler.speechDownload,
    freeSpace: { SharedSummaryModels.freeSpace() },
    isAtWork: { SharedLine.line.isTranscribing(with: $0) })

  /// Load the downloaded model `id`, away from the main actor since it is large.
  ///
  /// - Throws: `TranscriptionFailure.modelUnavailable` if it is not on the phone, and
  ///   `TranscriptionFailure.modelFailed` if it cannot be loaded.
  static func load(_ id: ModelID) async throws -> Transcriber<SpeechModel> {
    guard let downloaded = models.download.downloaded, downloaded.id == id else {
      throw TranscriptionFailure.modelUnavailable
    }
    let weights = downloaded.directory.appending(path: SpeechModelOption.weights)
    let voices = downloaded.directory.appending(path: SpeechModelOption.voices)
    let foreground = Foreground.shared
    return try await Task.detached(priority: .userInitiated) {
      Transcriber(
        recognizer: try SpeechModel(
          weights: weights, voices: voices, mayUseGPU: { foreground.isIn }))
    }.value
  }
}
