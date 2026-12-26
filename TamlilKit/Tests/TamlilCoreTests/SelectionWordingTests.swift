import Testing

import TamlilCore

/// Specify how the screens speak of what a person has selected.
@Suite struct SelectionWordingTests {
  /// Guard the title of the list while selecting, also before anything is.
  @Test func saysHowManyAreSelected() {
    #expect(selectionText(0) == "0 Selected")
    #expect(selectionText(2) == "2 Selected")
  }

  /// Guard the title of moving, which has room for one kind of thing only.
  @Test func saysWhatIsMoved() {
    #expect(moveText(entries: 1, folders: 0) == "Move 1 Recording")
    #expect(moveText(entries: 2, folders: 0) == "Move 2 Recordings")
    #expect(moveText(entries: 0, folders: 1) == "Move 1 Folder")
    #expect(moveText(entries: 2, folders: 1) == "Move Selection")
  }

  /// Guard the title of the Tags, which are of one Entry or of several.
  @Test func saysWhoseTagsTheyAre() {
    #expect(tagsText(1) == "Tags")
    #expect(tagsText(2) == "Tags for 2 Recordings")
  }

  /// Guard what the marks mean, which needs saying only when they can differ.
  @Test func explainsTheMarksOfTags() {
    #expect(tagMarksText(1) == nil)
    #expect(
      tagMarksText(2)
        == "A check means both recordings have the tag, and a dash that one does.")
    #expect(
      tagMarksText(3)
        == "A check means all 3 recordings have the tag, and a dash that some do.")
  }
}
