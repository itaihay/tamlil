/// What deleting one or more things of the Library would take away, and how the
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

  /// The question itself, which for one thing alone has its `name`.
  public func question(naming name: String? = nil) -> String {
    let deleted = name.map(quoted) ?? contentText(entries: entryCount, folders: folderCount)
    return "Delete \(deleted)?"
  }

  /// What follows from each answer. The more there is to choose from the fewer words it
  /// takes, since in the largest text only two lines of it are in view at a time.
  public var explanation: String {
    if folderCount == 0 {
      return (entryCount == 1 ? "Its audio and transcript" : "Their audio and transcripts")
        + " will be removed from Tamlil. This can't be undone."
    }
    return entryCount > 0 ? explanationWithEntries : explanationOfFolders
  }

  /// The same for Folders alone, in the words used for a single one.
  private var explanationOfFolders: String {
    let isOne = folderCount == 1
    guard offersToKeep else { return isOne ? "The folder is empty." : "The folders are empty." }
    let holders = isOne ? "It holds" : "They hold"
    if innerEntryCount == 0 {
      return
        "\(holders) no recordings, only other folders. If you keep them, they move up one level."
    }
    return "\(holders) \(recordingCountText(innerEntryCount)). If you keep what is in "
      + "\(isOne ? "it" : "them"), that moves up one level. If you delete it, the audio and "
      + "transcripts are removed from Tamlil, which can't be undone."
  }

  /// The same for Folders beside Entries, which are gone whatever becomes of the Folders.
  private var explanationWithEntries: String {
    let selected = recordingCountText(entryCount)
    guard offersToKeep else {
      return (folderCount == 1 ? "The folder is empty." : "The folders are empty.")
        + " The audio and transcripts of the \(selected) will be removed from Tamlil. This "
        + "can't be undone."
    }
    // First, because it is what is lost even by the milder answer.
    let lost = "\(selected) \(entryCount == 1 ? "goes" : "go") for good either way."
    if innerEntryCount == 0 {
      return "\(lost) Inside are only other folders, which move up one level if you keep them."
    }
    return "\(lost) The rest moves up one level if you keep it. Deleting everything removes "
      + "\(entryCount + innerEntryCount)."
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
