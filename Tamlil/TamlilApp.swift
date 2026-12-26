import SwiftUI
import TamlilCore

/// Show the Library at launch while the bundled speech model loads.
@main
struct TamlilApp: App {
  /// The Recordings other apps have shared, kept here rather than in the
  /// screen that shows them because sharing one can launch the app, and so
  /// precede that screen.
  ///
  /// Static because making it deletes what an earlier run left behind. It has
  /// to happen once, before anything arrives, and the default of a `@State` may
  /// be made more often than that.
  private static let sharedRecordings = SharedRecordings()

  @Environment(\.scenePhase) private var scenePhase

  init() { Theme.inkBarTitles() }

  var body: some Scene {
    WindowGroup {
      MainScreen(
        library: SharedLibrary.library, line: SharedLine.line, loader: SharedLine.loader,
        sharedRecordings: Self.sharedRecordings
      )
      .tint(Theme.blue)
      .task { await SharedLine.loader.load() }
      .onOpenURL { Self.sharedRecordings.receive($0) }
      .onChange(of: scenePhase, initial: true) {
        if scenePhase == .active { SharedLine.line.returnedToForeground() }
      }
    }
  }
}
