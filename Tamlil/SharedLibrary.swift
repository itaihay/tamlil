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
  /// The Library in Application Support, which the phone's backup includes,
  /// transcribing through the transcriber the Action uses too.
  static let library = Library(
    directory: URL.applicationSupportDirectory.appending(path: "Library"), model: .bundled,
    continued: SharedTranscriber.continued
  ) {
    try await SharedTranscriber.transcriber()
  }
}
