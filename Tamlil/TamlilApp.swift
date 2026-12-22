import SwiftUI
import TamlilCore
import TamlilEngine

/// Load the bundled speech model at launch, then offer to transcribe a
/// Recording with it, or say that it could not be loaded.
@main
struct TamlilApp: App {
  @State private var loader = ModelLoader { try SpeechModel.bundled() }

  var body: some Scene {
    WindowGroup {
      Group {
        if let model = loader.model {
          RecordingScreen(model: model)
        } else {
          ModelStatusScreen(status: loader.status)
        }
      }
      .task { await loader.load() }
    }
  }
}
