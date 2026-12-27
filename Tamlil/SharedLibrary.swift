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
    writer: { SharedSummaryModels.models.writer })

  /// The Recordings that were shared and not saved yet. They are in Application Support too,
  /// and so in the backup, but outside the directory of the Library.
  static let unsaved = UnsavedRecordings(
    directory: URL.applicationSupportDirectory.appending(path: "Unsaved"), library: library)
}
