/// Why the person is told something: nothing was saved of a file they added or shared, or
/// something was not deleted, moved or changed.
public enum NoticeReason: Equatable, Sendable {
  /// This Entry already holds the file.
  case alreadySaved(Entry.ID)
  case notAdded(AdditionFailure)
  /// This Entry could not be deleted.
  case notDeleted(Entry.ID)
  case folderNotDeleted(FolderFailure)
  /// One Entry or Folder stayed where it was.
  case notMoved(FolderFailure)
  /// Several stayed where they were, or some of them did.
  case notAllMoved(FolderFailure)
  /// Several things were to be deleted, and some of them or all are still there.
  case notAllDeleted(FolderFailure)
  /// A Tag may still have its old name, or still be, on some Entries.
  case tagNotRenamed
  case tagNotRemoved
  /// A Recording that was shared could not be kept, and is not listed.
  case notKept
  /// This Unsaved Recording could not be saved, and is still there.
  case notSaved(UnsavedRecording.ID, AdditionFailure)
  /// This Unsaved Recording could not be dismissed.
  case notDismissed(UnsavedRecording.ID)
  /// All were to be saved, and these are still there.
  case notAllSaved(Set<UnsavedRecording.ID>, AdditionFailure)
  /// All were to be dismissed, and these are still there.
  case notAllDismissed(Set<UnsavedRecording.ID>)

  /// The Entry it is about, without which there is nothing left to say.
  public var entry: Entry.ID? {
    switch self {
    case .alreadySaved(let id), .notDeleted(let id): id
    case .notAdded, .folderNotDeleted, .notMoved, .notAllMoved, .notAllDeleted,
      .tagNotRenamed, .tagNotRemoved, .notKept, .notSaved, .notDismissed,
      .notAllSaved, .notAllDismissed:
      nil
    }
  }

  /// The Unsaved Recordings it is about, if it is about any. Once none of them is left there
  /// is nothing to say.
  public var unsaved: Set<UnsavedRecording.ID>? {
    switch self {
    case .notSaved(let id, _), .notDismissed(let id): [id]
    case .notAllSaved(let ids, _), .notAllDismissed(let ids): ids
    default: nil
    }
  }

  /// Whether it tells how sorting into Folders went, which the next change to
  /// them makes old news.
  public var isAboutFolders: Bool {
    switch self {
    case .folderNotDeleted, .notMoved, .notAllMoved, .notAllDeleted: true
    default: false
    }
  }

  /// Whether it tells how changing a Tag went, which the next change to one makes
  /// old news.
  public var isAboutTags: Bool {
    switch self {
    case .tagNotRenamed, .tagNotRemoved: true
    default: false
    }
  }

  /// What the person is told. `name` is that of the file or, if there is none, of the Entry,
  /// Folder or Tag, and is not used when several things are concerned. `entryName` is what
  /// `entry` is called by now, if there is one.
  public func text(about name: String, entryName: String? = nil) -> String {
    let named = quoted(name)
    return switch self {
    case .alreadySaved: alreadySavedText(name, as: entryName ?? name)
    case .notAdded(let failure): "\(named) wasn't added. \(failure.message)"
    case .notDeleted: "\(quoted(entryName ?? name)) couldn't be deleted."
    case .folderNotDeleted(.notWritten):
      "\(named) couldn't be deleted. What is left of it is still there."
    case .folderNotDeleted(let failure):
      "\(named) wasn't deleted. \(failure.message)\(remedy(for: failure))"
    case .notAllDeleted(.notWritten):
      "Not everything was deleted. What is left is still there."
    case .notAllDeleted(let failure):
      "Nothing was deleted. \(failure.message)\(remedy(for: failure))"
    case .notMoved(let failure): "\(named) wasn't moved. \(failure.message)"
    case .notAllMoved(.notWritten):
      "Not everything was moved. \(FolderFailure.notWritten.message)"
    case .notAllMoved(let failure): "Nothing was moved. \(failure.message)"
    case .tagNotRenamed:
      "\(named) wasn't renamed on every recording. Check that there is enough free space, then "
        + "rename it again."
    case .tagNotRemoved:
      "\(named) wasn't removed from every recording. Check that there is enough free space, "
        + "then remove it again."
    case .notKept:
      "\(named) wasn't kept. Check that there is enough free space, then share it again."
    case .notSaved(_, let failure): "\(named) wasn't saved. \(failure.message)"
    case .notDismissed: "\(named) couldn't be dismissed."
    case .notAllSaved(_, .notSaved):
      "Not everything was saved. Check that there is enough free space."
    case .notAllSaved(_, .unreadableRecording):
      "Not everything was saved. What is left can't be read as audio."
    case .notAllDismissed: "Not everything was dismissed. What is left is still there."
    }
  }

  /// Say how to get past a `failure` to delete a Folder and keep what is in it, after a
  /// space, or nothing if there is no more to say.
  private func remedy(for failure: FolderFailure) -> String {
    guard case .namesTaken(let names) = failure else { return "" }
    return names.count == 1 ? " Rename one of the two first." : " Rename one of each two first."
  }
}
