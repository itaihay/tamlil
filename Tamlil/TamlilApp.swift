import SwiftUI
import TamlilCore
import TamlilEngine

/// Load the bundled speech model at launch and show how that went.
@main
struct TamlilApp: App {
  @State private var loader = ModelLoader { try SpeechModel.bundled() }

  var body: some Scene {
    WindowGroup {
      ModelStatusScreen(status: loader.status)
        .task { await loader.load() }
    }
  }
}
