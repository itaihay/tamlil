import SwiftUI
import TamlilCore
import Testing
import UIKit

@testable import Tamlil

/// Specify that the app carries the face its Transcripts are set in.
@Suite struct TranscriptFaceTests {
  /// Guard against the system's font standing in for it without a word, which is what
  /// happens when the file, its entry in Info.plist and its name do not agree.
  @Test func isFoundByItsName() throws {
    let face = try #require(UIFont(name: Theme.Style.transcriptFace, size: 20))

    #expect(face.familyName == "Frank Ruhl Libre")
  }

  /// Guard against the system's font standing in for it where the text is drawn, and
  /// against a size other than the one the person set.
  @MainActor @Test func isWhatTranscriptsAreSetIn() {
    let standard = Theme.Style.transcript(.standard, at: .large)
    let largest = Theme.Style.transcript(.largest, at: .large)

    #expect(standard.fontName == Theme.Style.transcriptFace)
    #expect(abs(standard.pointSize - 20) < 0.5)
    #expect(abs(largest.pointSize - 30) < 0.5)
    #expect(Theme.Style.transcript(.standard, at: .accessibility3).pointSize > 30)
  }

  /// Guard that its licence comes with it, as the licence asks.
  @Test func comesWithItsLicence() {
    #expect(Bundle.main.url(forResource: "FrankRuhlLibre-OFL", withExtension: "txt") != nil)
  }
}
