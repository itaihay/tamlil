import SwiftUI
import TamlilCore

/// Show the Library at launch while the bundled speech model loads.
@main
struct TamlilApp: App {
  /// The Recordings other apps have shared, kept here rather than in the
  /// screen that shows them because sharing one can launch the app, and so
  /// precede that screen.
  @State private var sharedRecordings = SharedRecordings()

  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      MainScreen(
        library: SharedLibrary.library, loader: SharedTranscriber.loader,
        sharedRecordings: sharedRecordings
      )
      .task { await SharedTranscriber.loader.load() }
      .onOpenURL { sharedRecordings.receive($0) }
      .onChange(of: scenePhase, initial: true) {
        if scenePhase == .active { SharedTranscriber.continued.returnedToForeground() }
      }
    }
  }
}
