import SwiftUI
import TamlilCore
import TamlilEngine

/// Load the bundled speech model at launch, then offer to transcribe a
/// Recording with it, or say that it could not be loaded.
@main
struct TamlilApp: App {
  /// The one transcriber for the whole app: Transcriptions run one at a
  /// time only among those requested of the same transcriber.
  @State private var loader = ModelLoader { try Transcriber(recognizer: SpeechModel.bundled()) }

  var body: some Scene {
    WindowGroup {
      Group {
        if let transcriber = loader.model {
          RecordingScreen(transcriber: transcriber)
        } else {
          ModelStatusScreen(status: loader.status)
        }
      }
      .task { await loader.load() }
    }
  }
}
