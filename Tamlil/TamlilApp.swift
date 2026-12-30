import SwiftUI
import TamlilCore

/// Show the Library at launch while the bundled speech model loads.
@main
struct TamlilApp: App {
  /// How large every Transcript is set, wherever it is shown.
  @State private var textSize = TextSizeSetting()

  @Environment(\.scenePhase) private var scenePhase

  init() { Theme.inkBarTitles() }

  /// Whether any model is on its way.
  private var isDownloading: Bool {
    SharedSummaryModels.models.isDownloading || SharedSpeechModels.models.isDownloading
  }

  var body: some Scene {
    WindowGroup {
      MainScreen(
        library: SharedLibrary.library, unsaved: SharedLibrary.unsaved,
        loader: SharedLine.loader, player: SharedPlayer.player
      )
      .tint(Theme.blue)
      .environment(textSize)
      .environment(SharedSummaryModels.models)
      .environment(SharedSpeechModels.models)
      .task { await SharedLine.loader.load() }
      .task {
        SharedSummaryModels.models.start()
        SharedSpeechModels.models.start()
      }
      .onChange(of: SharedSummaryModels.models.current?.downloaded?.id) {
        SharedLibrary.library.spellWords()
      }
      .onChange(of: isDownloading) { _, isDownloading in
        // The system may end it early once the phone locks, so the phone does not do that by
        // itself while Tamlil is open.
        UIApplication.shared.isIdleTimerDisabled = isDownloading
      }
      .onOpenURL { SharedLibrary.unsaved.receive($0, options: .lastChosen) }
      .onChange(of: scenePhase, initial: true) {
        switch scenePhase {
        case .active:
          SharedLine.line.returnedToForeground()
          SharedSummaryModels.models.returnedToForeground()
          SharedSpeechModels.models.returnedToForeground()
          SharedLibrary.library.spellWords()
        // Not when it is only inactive, as it is while Control Center is open or
        // a notification is pulled down.
        case .background: SharedPlayer.player.pause()
        default: break
        }
      }
    }
  }
}
