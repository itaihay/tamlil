import Foundation
import Testing

import TamlilCore

/// Specify the TXT file that a Transcript leaves Tamlil as.
@Suite struct TranscriptFileTests {
  func name(for recordingName: String) -> String {
    TranscriptFile(recordingName: recordingName, text: "").name
  }

  @Test(arguments: [
    ("ישיבת צוות – תקציב", "ישיבת צוות – תקציב.txt"),
    ("Episode 1.5", "Episode 1.5.txt"),
    ("12/3: דנה\nורונית", "12-3- דנה-ורונית.txt"),
    ("..hidden ", "hidden.txt"),
    (" / ", "-.txt"),
    ("...", "Transcript.txt"),
    ("", "Transcript.txt"),
  ])
  func isNamedAfterTheRecording(recordingName: String, expected: String) {
    #expect(name(for: recordingName) == expected)
  }

  /// Guard the length that a file system allows, which is in bytes, with a whole letter at the
  /// end.
  @Test(arguments: ["ש", "👩‍👩‍👧"])
  func shortensANameThatIsTooLong(character: String) {
    let name = name(for: String(repeating: character, count: 300))
    #expect(name.utf8.count <= 255)
    #expect(name.hasSuffix("\(character).txt"))
  }

  /// Guard the mark by which other apps know that the Hebrew is in UTF-8.
  @Test func beginsWithTheMarkOfItsEncoding() {
    let file = TranscriptFile(recordingName: "שיחה", text: "[0:03] שלום\nלכם")
    #expect(file.contents.prefix(3) == Data([0xEF, 0xBB, 0xBF]))
    #expect(file.contents.dropFirst(3) == Data("[0:03] שלום\nלכם".utf8))
  }

  /// Guard that the text of one Recording does not stay on disk after another was shared, and
  /// that the same one can be shared again.
  @Test func leavesOnlyTheLastFileInItsFolder() throws {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    _ = try TranscriptFile(recordingName: "ראשונה", text: "אחת").write(in: folder)
    _ = try TranscriptFile(recordingName: "שנייה", text: "שתיים").write(in: folder)
    let last = TranscriptFile(recordingName: "שנייה", text: "שלוש")
    let place = try last.write(in: folder)

    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
    #expect(place.lastPathComponent == "שנייה.txt")
    #expect(try Data(contentsOf: place) == last.contents)
  }
}
