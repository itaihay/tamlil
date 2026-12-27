import Foundation
import TamlilCore
import Testing

/// Specify what the Library tells a person when it did not do what they asked.
@Suite struct NoticeReasonTests {
  private let entry = UUID()

  /// The file or the thing `reason` is about, called "Memo".
  private func text(_ reason: NoticeReason, entryName: String? = nil) -> String {
    reason.text(about: "Memo", entryName: entryName)
      .filter { $0 != "\u{2068}" && $0 != "\u{2069}" }
  }

  /// Guard the name an Entry has by now against the one it had when something went wrong.
  @Test func callsAnEntryByTheNameItHasNow() {
    #expect(text(.alreadySaved(entry), entryName: "Memo") == "“Memo” is already in the Library.")
    #expect(
      text(.alreadySaved(entry), entryName: "Talk")
        == "“Memo” is already in the Library, as “Talk”.")
    #expect(text(.notDeleted(entry), entryName: "Talk") == "“Talk” couldn't be deleted.")
    #expect(text(.notDeleted(entry)) == "“Memo” couldn't be deleted.")
  }

  /// Guard why a file was not added, in the words used elsewhere.
  @Test func saysWhyAFileWasNotAdded() {
    #expect(
      text(.notAdded(.notSaved)) == "“Memo” wasn't added. \(AdditionFailure.notSaved.message)")
  }

  /// Guard the way on when names are in the way, and that what is half done is not called
  /// undone.
  @Test func saysWhatBecameOfFoldersAndWhatToDo() {
    let taken = FolderFailure.namesTaken(["Work"])
    #expect(
      text(.folderNotDeleted(taken))
        == "“Memo” wasn't deleted. There is already a folder named “Work” in that place. Rename "
        + "one of the two first.")
    #expect(
      text(.notAllDeleted(.namesTaken(["Work", "Home"])))
        == "Nothing was deleted. There are already folders with these names in that place: "
        + "“Work”, “Home”. Rename one of each two first.")
    #expect(
      text(.folderNotDeleted(.notWritten))
        == "“Memo” couldn't be deleted. What is left of it is still there.")
    #expect(
      text(.notAllDeleted(.notWritten))
        == "Not everything was deleted. What is left is still there.")
    #expect(
      text(.notMoved(taken))
        == "“Memo” wasn't moved. There is already a folder named “Work” in that place.")
    #expect(
      text(.notAllMoved(.insideItself))
        == "Nothing was moved. A folder can't be moved into itself.")
    #expect(
      text(.notAllMoved(.notWritten))
        == "Not everything was moved. Check that there is enough free space.")
  }

  /// Guard Tags, which may have changed on some Entries and not on others.
  @Test func saysToDoAgainWhatWasDoneToSomeTags() {
    #expect(
      text(.tagNotRenamed)
        == "“Memo” wasn't renamed on every recording. Check that there is enough free space, "
        + "then rename it again.")
    #expect(
      text(.tagNotRemoved)
        == "“Memo” wasn't removed from every recording. Check that there is enough free space, "
        + "then remove it again.")
  }

  /// Guard a Recording that was shared: that it has to be shared again if nothing is listed,
  /// and is still there if something is.
  @Test func saysWhatWasNotDoneWithASharedRecording() {
    #expect(
      text(.notKept)
        == "“Memo” wasn't kept. Check that there is enough free space, then share it again.")
    #expect(
      text(.notSaved(entry, .notSaved))
        == "“Memo” wasn't saved. It couldn't be copied. Check that there is enough free space.")
    #expect(text(.notDismissed(entry)) == "“Memo” couldn't be dismissed.")
    #expect(NoticeReason.notSaved(entry, .notSaved).unsaved == [entry])
    #expect(NoticeReason.notDismissed(entry).unsaved == [entry])
    #expect(NoticeReason.notKept.unsaved == nil)
  }

  /// Guard the one notice there is when several were to be saved or dismissed: it says what to
  /// do about what is left, or why nothing can be done, and goes with the last of that.
  @Test func saysWhatIsLeftOfSeveralSharedRecordings() {
    #expect(
      text(.notAllSaved([entry], .notSaved))
        == "Not everything was saved. Check that there is enough free space.")
    #expect(
      text(.notAllSaved([entry], .unreadableRecording))
        == "Not everything was saved. What is left can't be read as audio.")
    #expect(
      text(.notAllDismissed([entry]))
        == "Not everything was dismissed. What is left is still there.")
    let other = UUID()
    #expect(NoticeReason.notAllSaved([entry, other], .notSaved).unsaved == [entry, other])
    #expect(NoticeReason.notAllDismissed([entry]).unsaved == [entry])
  }

  /// Guard which notices the next change makes old news, and which go with their Entry.
  @Test func knowsWhatItIsAbout() {
    #expect(NoticeReason.notMoved(.notWritten).isAboutFolders)
    #expect(!NoticeReason.notDeleted(entry).isAboutFolders)
    #expect(NoticeReason.tagNotRemoved.isAboutTags)
    #expect(!NoticeReason.notAllDeleted(.notWritten).isAboutTags)
    #expect(NoticeReason.alreadySaved(entry).entry == entry)
    #expect(NoticeReason.tagNotRenamed.entry == nil)
  }
}
