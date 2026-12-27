import Foundation
import TamlilCore
import TamlilEngine

/// Hold the one Library of the whole process, and the Unsaved Recordings beside it.
///
/// They are made when the first screen asks for them and not when the process
/// starts, because opening the second starts on what is waiting in both, and a shortcut
/// can launch the app in the background only to run the Action.
@MainActor
enum SharedLibrary {
  /// The Library in Application Support, which the phone's backup includes, playing
  /// through the player every screen shows.
  static let library = Library(
    directory: URL.applicationSupportDirectory.appending(path: "Library"), model: .bundled,
    line: SharedLine.line, player: SharedPlayer.player,
    writer: writer)

  /// The Recordings that were shared and not saved yet. They are in Application Support too,
  /// and so in the backup, but outside the directory of the Library.
  static let unsaved = UnsavedRecordings(
    directory: URL.applicationSupportDirectory.appending(path: "Unsaved"), library: library)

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
