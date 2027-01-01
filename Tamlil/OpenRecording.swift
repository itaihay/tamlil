import Foundation
import TamlilCore
import TamlilEngine

/// A Recording whose page is open, as it is now, with whoever keeps it: the Library, or
/// `UnsavedRecordings` for as long as it is not saved.
///
/// It has the same id before and after, so its page stays the same one when it is saved.
@MainActor
struct OpenRecording {
  let recording: any KeptRecording
  let keeper: any RecordingKeeper

  /// Its Entry, or `nil` if it is not saved.
  let entry: Entry?

  /// Whether it is not saved and can be.
  let canBeSaved: Bool

  let id: UUID

  var isSaved: Bool { entry != nil }

  /// Whether opening it shows the screen that asks for its options, and not a page: it was shared,
  /// and is neither started nor saved.
  var opensOptions: Bool { !isSaved && recording.state == .notStarted }

  /// What the player knows it by.
  var playable: PlayableRecording { isSaved ? .entry(id) : .unsaved(id) }

  /// Look for the Recording `id` in both places. It is `nil` once it was deleted or dismissed.
  init?(
    _ id: UUID, in library: Library<SpeechModel>, or unsaved: UnsavedRecordings<SpeechModel>
  ) {
    self.id = id
    if let entry = library.entries.first(where: { $0.id == id }) {
      self.entry = entry
      canBeSaved = false
      recording = entry
      keeper = library
    } else if let found = unsaved.recordings.first(where: { $0.id == id }) {
      entry = nil
      canBeSaved = found.canBeSaved
      recording = found
      keeper = unsaved
    } else {
      return nil
    }
  }
}
