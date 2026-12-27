import Foundation
import Testing

import TamlilCore

/// Specify what a shared Recording's page says of its place in the Library.
@Suite struct PlaceInLibraryTests {
  private let entry = UUID()

  /// Guard a person against tapping Done on a Recording they believe is kept.
  @Test func saysThatItIsNotSavedUntilItIs() {
    #expect(PlaceInLibrary.notSaved.warning == "Not saved")
    #expect(PlaceInLibrary.saving.warning == "Not saved")
    #expect(PlaceInLibrary.saved(entry).warning == nil)
  }

  /// Guard against calling a Recording unsaved that the Library holds, or may hold.
  @Test func doesNotSayThatOfOneInTheLibrary() {
    #expect(PlaceInLibrary.alreadySaved(entry).warning == nil)
    #expect(PlaceInLibrary.unknown.warning == nil)
  }

  /// Guard the question before the page closes, which is asked only when something is lost.
  @Test func losesTheTextUntilASaveHasBegun() {
    #expect(PlaceInLibrary.unknown.wouldLoseText)
    #expect(PlaceInLibrary.notSaved.wouldLoseText)
    #expect(!PlaceInLibrary.saving.wouldLoseText)
    #expect(!PlaceInLibrary.saved(entry).wouldLoseText)
    #expect(!PlaceInLibrary.alreadySaved(entry).wouldLoseText)
  }

  /// Guard the same question for a Summary, which an Entry that was there before does not
  /// take over.
  @Test func losesTheSummaryUnlessTheRecordingIsSavedFromItsPage() {
    #expect(PlaceInLibrary.unknown.wouldLoseSummary)
    #expect(PlaceInLibrary.notSaved.wouldLoseSummary)
    #expect(PlaceInLibrary.alreadySaved(entry).wouldLoseSummary)
    #expect(!PlaceInLibrary.saving.wouldLoseSummary)
    #expect(!PlaceInLibrary.saved(entry).wouldLoseSummary)
  }

  /// Guard against a button that does nothing, or that saves what the Library may hold.
  @Test func offersItsButtonOnlyWhenThereIsSomethingToDo() {
    #expect(PlaceInLibrary.notSaved.canBeUsed)
    #expect(PlaceInLibrary.alreadySaved(entry).canBeUsed)
    #expect(!PlaceInLibrary.unknown.canBeUsed)
    #expect(!PlaceInLibrary.saving.canBeUsed)
    #expect(!PlaceInLibrary.saved(entry).canBeUsed)
  }

  /// Guard "Saved to Library", which is read and not tapped.
  @Test func isDoneOnlyOnceItWasSavedFromItsPage() {
    #expect(PlaceInLibrary.saved(entry).isDone)
    #expect(!PlaceInLibrary.alreadySaved(entry).isDone)
    #expect(!PlaceInLibrary.saving.isDone)
  }

  /// Guard the names of the one button there is for it.
  @Test func namesWhatCanBeDone() {
    #expect(PlaceInLibrary.unknown.buttonTitle == "Save to Library")
    #expect(PlaceInLibrary.notSaved.buttonTitle == "Save to Library")
    #expect(PlaceInLibrary.saving.buttonTitle == "Saving…")
    #expect(PlaceInLibrary.saved(entry).buttonTitle == "Saved to Library")
    #expect(PlaceInLibrary.alreadySaved(entry).buttonTitle == "Jump to Entry")
  }

  /// Guard that what is read in a crowded bar is what Voice Control finds the button by.
  @Test func shortensANameToItsStart() {
    #expect(PlaceInLibrary.notSaved.shortButtonTitle == "Save")
    #expect(PlaceInLibrary.saved(entry).shortButtonTitle == "Saved")
    #expect(PlaceInLibrary.alreadySaved(entry).shortButtonTitle == "Jump")
    for place in [
      PlaceInLibrary.unknown, .notSaved, .saving, .saved(entry), .alreadySaved(entry),
    ] {
      #expect(place.buttonTitle.hasPrefix(place.shortButtonTitle))
    }
  }
}
