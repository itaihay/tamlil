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
  private static let sharedRecordings = SharedRecordings(player: SharedPlayer.player)

  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      MainScreen(
        library: SharedLibrary.library, line: SharedLine.line, loader: SharedLine.loader,
        player: SharedPlayer.player, sharedRecordings: Self.sharedRecordings
      )
      .task { await SharedLine.loader.load() }
      .onOpenURL { Self.sharedRecordings.receive($0) }
      .onChange(of: scenePhase, initial: true) {
        switch scenePhase {
        case .active: SharedLine.line.returnedToForeground()
        // Not when it is only inactive, as it is while Control Center is open or
        // a notification is pulled down.
        case .background: SharedPlayer.player.pause()
        default: break
        }
      }
    }
  }
}
