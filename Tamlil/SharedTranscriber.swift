import TamlilCore
import TamlilEngine

/// Hold the one transcriber of the whole process.
///
/// The app's screen and its **Transcribe Recording** Action both transcribe
/// through this, and that alone is what keeps their Transcriptions out of
/// each other's way: a transcriber runs one Transcription at a time, but
/// only among those asked of the same instance. One instance can serve both
/// because the Action runs in the app's own process, which is what
/// `TranscribeRecordingIntent.allowedExecutionTargets` pins down.
@MainActor
enum SharedTranscriber {
  /// The loader that owns the speech model and the transcriber over it.
  ///
  /// The screen watches its status, and the Action waits on the same load
  /// rather than reading a second copy of the weights.
  static let loader = ModelLoader { try Transcriber(recognizer: SpeechModel.bundled()) }

  /// What keeps the app's Transcriptions going once the person leaves it, and
  /// follows the Action's, which they may have to wait for.
  static let continued = ContinuedTranscriptions(scheduler: ContinuedProcessingScheduler.shared)

  /// Return the one transcriber, loading the speech model the first time it
  /// is asked for.
  ///
  /// - Throws: `TranscriptionFailure.modelUnavailable` when the model cannot
  ///   be loaded, since without it nothing can be transcribed.
  static func transcriber() async throws -> Transcriber<SpeechModel> {
    await loader.load()
    guard let transcriber = loader.model else { throw TranscriptionFailure.modelUnavailable }
    return transcriber
  }
}
