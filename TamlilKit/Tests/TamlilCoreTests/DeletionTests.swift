import Testing

import TamlilCore

/// Specify what a person is asked before several things are deleted at once.
@Suite struct DeletionTests {
  private func deletion(
    entries: Int = 0, folders: Int = 0, innerEntries: Int = 0, innerFolders: Int = 0
  ) -> Deletion {
    Deletion(
      entryCount: entries, folderCount: folders, innerEntryCount: innerEntries,
      innerFolderCount: innerFolders)
  }

  /// Guard Entries alone: one question, with how many are gone for good.
  @Test func asksAboutEntries() {
    let deletion = deletion(entries: 3)

    #expect(deletion.question == "Delete 3 Recordings?")
    #expect(
      deletion.explanation
        == "Their audio and transcripts will be removed from Tamlil. This can't be undone.")
    #expect(!deletion.offersToKeep)
    #expect(deletion.deleteText == "Delete")
  }

  /// Guard Folders with nothing in them, about which there is nothing to choose.
  @Test func asksAboutEmptyFolders() {
    let alone = deletion(folders: 2)
    #expect(alone.question == "Delete 2 Folders?")
    #expect(alone.explanation == "The folders are empty.")
    #expect(!alone.offersToKeep)

    let besideEntries = deletion(entries: 2, folders: 1)
    #expect(besideEntries.question == "Delete 2 Recordings and 1 Folder?")
    #expect(
      besideEntries.explanation
        == "The folder is empty. The audio and transcripts of the 2 recordings will be removed "
        + "from Tamlil. This can't be undone.")
    #expect(!besideEntries.offersToKeep)
  }

  /// Guard the choice about Folders that hold something, which is the one asked about a
  /// single Folder.
  @Test func offersToKeepWhatIsInFolders() {
    let withEntries = deletion(folders: 2, innerEntries: 5, innerFolders: 1)
    #expect(
      withEntries.explanation
        == "They hold 5 recordings. If you keep what is in them, that moves up one level. If you "
        + "delete it, the audio and transcripts are removed from Tamlil, which can't be undone.")
    #expect(withEntries.offersToKeep)
    #expect(withEntries.keepText == "Keep Recordings")
    #expect(withEntries.deleteText == "Delete Recordings")

    let withFolders = deletion(folders: 2, innerFolders: 1)
    #expect(
      withFolders.explanation
        == "They hold no recordings, only other folders. If you keep them, they move up one "
        + "level.")
    #expect(withFolders.keepText == "Keep Folders")
    #expect(withFolders.deleteText == "Delete Folders")
  }

  /// Guard against taking "keep" to mean the Entries that were chosen themselves: they
  /// are gone either way, and both numbers are said.
  @Test func saysWhatIsGoneEitherWay() {
    let several = deletion(entries: 2, folders: 2, innerEntries: 5)
    #expect(several.question == "Delete 2 Recordings and 2 Folders?")
    #expect(
      several.explanation
        == "The folders hold 5 recordings. If you keep what is in them, that moves up one level, "
        + "and only the 2 recordings you selected are removed from Tamlil. If you delete "
        + "everything, 7 recordings are removed. This can't be undone.")
    #expect(several.keepText == "Keep What Is Inside")
    #expect(several.deleteText == "Delete Everything")

    let one = deletion(entries: 1, folders: 1, innerEntries: 1)
    #expect(
      one.explanation
        == "The folder holds 1 recording. If you keep what is in it, that moves up one level, "
        + "and only the 1 recording you selected is removed from Tamlil. If you delete "
        + "everything, 2 recordings are removed. This can't be undone.")

    let onlyFolders = deletion(entries: 1, folders: 1, innerFolders: 2)
    #expect(
      onlyFolders.explanation
        == "The folder holds no recordings, only other folders. If you keep them, they move up "
        + "one level. Either way the 1 recording you selected is removed from Tamlil. This can't "
        + "be undone.")
    #expect(onlyFolders.keepText == "Keep What Is Inside")
  }
}
