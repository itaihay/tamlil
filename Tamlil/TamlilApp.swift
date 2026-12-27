import SwiftUI
import TamlilCore

/// Show the Library at launch while the bundled speech model loads.
@main
struct TamlilApp: App {
  /// How large every Transcript is set, wherever it is shown.
  @State private var textSize = TextSizeSetting()

  @Environment(\.scenePhase) private var scenePhase

  init() { Theme.inkBarTitles() }

  var body: some Scene {
    WindowGroup {
      MainScreen(
        library: SharedLibrary.library, unsaved: SharedLibrary.unsaved,
        loader: SharedLine.loader, player: SharedPlayer.player
      )
      .tint(Theme.blue)
      .environment(textSize)
      .environment(SharedSummaryModel.download)
      .task { await SharedLine.loader.load() }
      .task {
        // Without anything to write with it, the model is of no use to the person.
        if SharedLibrary.library.canSummarize { SharedSummaryModel.download.start() }
      }
      .onChange(of: SharedSummaryModel.download.state.isDownloading) { _, isDownloading in
        // The system may end it early once the phone locks, so the phone does not do that by
        // itself while Tamlil is open.
        UIApplication.shared.isIdleTimerDisabled = isDownloading
      }
      .onOpenURL { SharedLibrary.unsaved.receive($0, options: .lastChosen) }
      .onChange(of: scenePhase, initial: true) {
        switch scenePhase {
        case .active:
          SharedLine.line.returnedToForeground()
          SharedSummaryModel.download.returnedToForeground()
        // Not when it is only inactive, as it is while Control Center is open or
        // a notification is pulled down.
        case .background: SharedPlayer.player.pause()
        default: break
        }
      }
    }
  }
}
