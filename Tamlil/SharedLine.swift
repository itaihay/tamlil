import TamlilCore
import TamlilEngine

/// Hold the one Line of the whole process.
///
/// The Library, for its Transcriptions and its Summaries, the screen of a shared Recording
/// and both Actions all go through it, which is what keeps them out of each other's way. The
/// Actions can because they run in the app's own process, as
/// `TranscribeRecordingIntent.allowedExecutionTargets` pins down.
@MainActor
enum SharedLine {
  /// The loader that owns the speech model and the transcriber over it.
  ///
  /// The main screen watches its status, and the Line waits on the same load
  /// rather than reading a second copy of the weights.
  static let loader = ModelLoader { try Transcriber(recognizer: SpeechModel.bundled()) }

  static let line: Line<SpeechModel> = Line(scheduler: ContinuedProcessingScheduler.line) {
    await loader.load()
    guard let transcriber = loader.model else { throw TranscriptionFailure.modelUnavailable }
    return transcriber
  }
}
