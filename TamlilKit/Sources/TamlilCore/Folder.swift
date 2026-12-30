import Foundation

/// Hold one Folder of the Library, as the screens present it.
///
/// The place a Folder or an Entry is in is given as the id of a Folder, or as
/// `nil` for the main page.
public struct Folder: Identifiable, Equatable, Sendable {
  public let id: UUID

  /// What the person calls it, which no other Folder in the same place is
  /// called, whatever the case of its letters.
  public let name: String

  /// How many Entries are in it, those of its inner Folders included.
  public let entryCount: Int

  /// Whether it holds neither Entries nor other Folders.
  public let isEmpty: Bool

  /// How many of its Entries, at any depth, are being transcribed.
  public let runningCount: Int

  /// How many of its Entries, at any depth, are waiting.
  public let waitingCount: Int

  /// Whether the Transcription of an Entry anywhere inside it failed or was
  /// interrupted, and has not been tried again. One that the person cancelled
  /// does not count, nor one that they have yet to start, since they know of it.
  public let hasProblem: Bool

  /// Whether an Entry anywhere inside it is waiting or being transcribed.
  public var isUnderway: Bool { runningCount > 0 || waitingCount > 0 }

  /// How many Entries it holds, in words.
  public var recordingCountText: String { TamlilCore.recordingCountText(entryCount) }

  /// The same at the end of its row: the number alone, or a word where there is nothing in
  /// it at all.
  public var countText: String { isEmpty ? "Empty" : "\(entryCount)" }

  /// What VoiceOver says for that, since a number alone does not say of what.
  public var spokenCountText: String { isEmpty ? countText : recordingCountText }

  /// The words for what is running inside it, or `nil` if nothing is.
  public var runningText: String? { runningCount > 0 ? "\(runningCount) running" : nil }

  /// The words for what is waiting inside it, or `nil` if nothing is.
  public var waitingText: String? { waitingCount > 0 ? "\(waitingCount) waiting" : nil }

  /// The words for `hasProblem`, or `nil` if there is nothing to look into.
  public var attentionText: String? { hasProblem ? "Needs attention" : nil }
}

/// Why something could not be done to a Folder or moved into one, in the words
/// shown for it.
public enum FolderFailure: Error, Equatable, Sendable {
  /// The name has nothing in it but spaces and line breaks.
  case blankName

  /// Folders with these names are already in the place the change would put
  /// another of the same name.
  case namesTaken([String])

  /// A Folder would end up inside itself.
  case insideItself

  /// The list of Folders is damaged or was written by a later version of
  /// Tamlil, and is left as it is.
  case unreadableFolders

  /// Not everything could be written to disk.
  case notWritten

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .blankName: "A folder needs a name."
    case .namesTaken(let names) where names.count == 1:
      "There is already a folder named \(quoted(names[0])) in that place."
    case .namesTaken(let names):
      "There are already folders with these names in that place: "
        + names.map(quoted).joined(separator: ", ") + "."
    case .insideItself: "A folder can't be moved into itself."
    case .unreadableFolders:
      "The saved folders couldn't be read, so they can't be changed. Your recordings are all on "
        + "the main page."
    case .notWritten: "Check that there is enough free space."
    }
  }
}
