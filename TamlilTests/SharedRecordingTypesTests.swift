import Foundation
import Testing
import UniformTypeIdentifiers

/// Specify what the built app tells the system about the files it opens,
/// which is what puts Tamlil in other apps' share sheets.
@Suite struct SharedRecordingTypesTests {
  /// Guard each format Tamlil reads, and the type Voice Memos shares its
  /// recordings as, which the general MPEG-4 type does not stand in for.
  @Test(arguments: [
    "com.apple.m4a-audio", UTType.mpeg4Audio.identifier, UTType.mp3.identifier,
    UTType.wav.identifier,
  ])
  func offersToOpen(_ type: String) throws {
    let documentTypes = try #require(
      Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
    let declared = documentTypes.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }

    #expect(declared.contains(type))
  }

  /// Guard that Tamlil asks for a copy of a shared file and not the original.
  @Test func asksForACopyOfTheFile() {
    let inPlace = Bundle.main.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace")

    #expect(inPlace as? Bool == false)
  }

  /// Guard the keys Xcode generates, which a hand-written Info.plist joins
  /// and must not replace.
  @Test func keepsTheGeneratedKeys() {
    #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Tamlil")
    #expect(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") != nil)
  }
}
