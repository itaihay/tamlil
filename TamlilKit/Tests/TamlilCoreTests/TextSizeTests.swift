import Foundation
import Testing

import TamlilCore

/// Specify the size that Transcripts are read in, which is one choice for all of
/// them.
@MainActor
@Suite(.serialized) struct TextSizeTests {
  /// Settings of this test alone, empty at its start.
  private let settings: UserDefaults

  init() throws {
    let name = "TextSizeTests"
    settings = try #require(UserDefaults(suiteName: name))
    settings.removePersistentDomain(forName: name)
  }

  /// Guard that the text is as designed until the person says otherwise.
  @Test func startsAtTheStandardSize() {
    #expect(TextSizeSetting(settings: settings).size == .standard)
    #expect(TextSize.standard.scale == 1)
  }

  /// Guard that a choice is still there after a restart, each of them.
  @Test(arguments: TextSize.allCases)
  func remembersTheChosenSize(_ size: TextSize) {
    TextSizeSetting(settings: settings).size = size

    #expect(TextSizeSetting(settings: settings).size == size)
  }

  /// Guard that a size this version does not know, as one written by another version
  /// may be, leaves text that can be read.
  @Test func passesOverASizeItDoesNotKnow() {
    TextSizeSetting(settings: settings).size = .largest
    for key in settings.dictionaryRepresentation().keys where key.contains("TextSize") {
      settings.set("enormous", forKey: key)
    }

    #expect(TextSizeSetting(settings: settings).size == .standard)
  }

  /// Guard that the choices are offered from small to large, that each differs from the
  /// one before enough to be seen, and that there is one below the standard and more
  /// than one above it.
  @Test func offersStepsThatGrow() {
    let scales = TextSize.allCases.map(\.scale)

    #expect(scales.count >= 4)
    #expect(zip(scales, scales.dropFirst()).allSatisfy { $1 >= $0 * 1.1 })
    #expect(scales.count { $0 < 1 } == 1)
    #expect(scales.count { $0 > 1 } > 1)
  }

  /// Guard that each step is named, and no two alike, since the name is all that
  /// VoiceOver has to tell them apart.
  @Test func namesEachStep() {
    let labels = TextSize.allCases.map(\.label)

    #expect(labels == ["Small", "Standard", "Large", "Larger", "Largest"])
  }
}
