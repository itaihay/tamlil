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

  /// Guard the names of the one button there is for it.
  @Test func namesWhatCanBeDone() {
    #expect(PlaceInLibrary.unknown.buttonTitle == "Save to Library")
    #expect(PlaceInLibrary.notSaved.buttonTitle == "Save to Library")
    #expect(PlaceInLibrary.saving.buttonTitle == "Saving…")
    #expect(PlaceInLibrary.saved(entry).buttonTitle == "Saved to Library")
    #expect(PlaceInLibrary.alreadySaved(entry).buttonTitle == "Jump to Entry")
  }
}
