import TamlilCore
import TamlilEngine

/// Hold the one Line of the whole process.
///
/// The Library and the Unsaved Recordings, for their Transcriptions and their Summaries, and
/// both Actions all go through it, which is what keeps them out of each other's way. The
/// Actions can because they run in the app's own process, as
/// `TranscribeRecordingIntent.allowedExecutionTargets` pins down.
@MainActor
enum SharedLine {
  /// The loader that owns the speech model that is part of the app and the transcriber over it.
  ///
  /// The main screen watches its status, and the Line waits on the same load
  /// rather than reading a second copy of the weights.
  static let loader = ModelLoader { try Transcriber(recognizer: SpeechModel.bundled()) }

  static let line: Line<SpeechModel> = Line(
    scheduler: ContinuedProcessingScheduler.line, speakers: SherpaSpeakers.bundled(),
    model: { SharedSpeechModels.models.current }
  ) { model in
    guard model == .bundled else { return try await SharedSpeechModels.load(model) }
    await loader.load()
    guard let transcriber = loader.model else { throw TranscriptionFailure.modelUnavailable }
    return transcriber
  }
}
