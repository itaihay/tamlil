/// What deleting several things of the Library at once would take away, and how the
/// person is asked about it. `Library.deletion(entries:folders:)` works it out.
public struct Deletion: Equatable, Sendable {
  /// How many Entries were chosen themselves.
  public let entryCount: Int

  /// How many Folders were chosen.
  public let folderCount: Int

  /// How many other Entries are in those Folders, at any depth.
  public let innerEntryCount: Int

  /// How many other Folders are in those Folders, at any depth.
  public let innerFolderCount: Int

  public init(entryCount: Int, folderCount: Int, innerEntryCount: Int, innerFolderCount: Int) {
    self.entryCount = entryCount
    self.folderCount = folderCount
    self.innerEntryCount = innerEntryCount
    self.innerFolderCount = innerFolderCount
  }

  /// Whether there is anything in the Folders, which the person may want to keep.
  public var offersToKeep: Bool { innerEntryCount > 0 || innerFolderCount > 0 }

  /// The question itself.
  public var question: String {
    "Delete \(contentText(entries: entryCount, folders: folderCount))?"
  }

  /// What follows from each answer.
  public var explanation: String {
    let isOneFolder = folderCount == 1
    let them = isOneFolder ? "it" : "them"
    let holders =
      (entryCount > 0 ? (isOneFolder ? "The folder" : "The folders") : isOneFolder ? "It" : "They")
      + (isOneFolder ? " holds" : " hold")
    let selected =
      "the \(recordingCountText(entryCount)) you selected \(entryCount == 1 ? "is" : "are") "
      + "removed from Tamlil."

    if folderCount == 0 {
      return (entryCount == 1 ? "Its audio and transcript" : "Their audio and transcripts")
        + " will be removed from Tamlil. This can't be undone."
    }
    if !offersToKeep {
      let empty = isOneFolder ? "The folder is empty." : "The folders are empty."
      guard entryCount > 0 else { return empty }
      return empty + " The audio and transcripts of the \(recordingCountText(entryCount)) will be "
        + "removed from Tamlil. This can't be undone."
    }
    if innerEntryCount == 0 {
      let choice =
        "\(holders) no recordings, only other folders. If you keep them, they move up one level."
      return entryCount == 0 ? choice : "\(choice) Either way \(selected) This can't be undone."
    }
    let keeping =
      "\(holders) \(recordingCountText(innerEntryCount)). If you keep what is in \(them), that "
      + "moves up one level"
    if entryCount == 0 {
      return keeping + ". If you delete it, the audio and transcripts are removed from Tamlil, "
        + "which can't be undone."
    }
    return keeping + ", and only \(selected) If you delete everything, "
      + "\(recordingCountText(entryCount + innerEntryCount)) are removed. This can't be undone."
  }

  /// The button that keeps what is in the Folders. Beside Entries that were chosen
  /// themselves it does not speak of recordings, since those are deleted all the same.
  public var keepText: String { entryCount > 0 ? "Keep What Is Inside" : "Keep \(contents)" }

  /// The button that deletes everything.
  public var deleteText: String {
    guard offersToKeep else { return "Delete" }
    return entryCount > 0 ? "Delete Everything" : "Delete \(contents)"
  }

  /// What the Folders hold, by the more important of the two.
  private var contents: String { innerEntryCount > 0 ? "Recordings" : "Folders" }
}
