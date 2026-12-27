import Foundation
import TamlilCore
import TamlilEngine

/// Hold the one Library of the whole process.
///
/// It is made when the first screen asks for it and not when the process
/// starts, because opening it starts on the Entries that are waiting, and a
/// shortcut can launch the app in the background only to run the Action.
@MainActor
enum SharedLibrary {
  /// The Library in Application Support, which the phone's backup includes, playing
  /// through the player every screen shows.
  static let library = Library(
    directory: URL.applicationSupportDirectory.appending(path: "Library"), model: .bundled,
    line: SharedLine.line, player: SharedPlayer.player,
    writer: writer)

  /// What writes Summaries. Until the downloaded model does (#93) that is a stand-in, which
  /// only someone building the app gets to see. The model is asked for all the same, though the
  /// stand-in does without it. **Summarize Text** writes with it as well, and is offered only
  /// where there is one.
  #if DEBUG
    static let writer: (any SummaryWriter)? = StandInWriter()
  #else
    static let writer: (any SummaryWriter)? = nil
  #endif
}
