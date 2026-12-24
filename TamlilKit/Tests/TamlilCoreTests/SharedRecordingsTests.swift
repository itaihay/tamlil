import Foundation
import Testing

import TamlilCore

/// Specify what becomes of the file behind a Recording shared to Tamlil.
@MainActor
@Suite struct SharedRecordingsTests {
  /// A directory for one test, in which the app's container and somebody
  /// else's files lie side by side.
  private let root = FileManager.default.temporaryDirectory
    .appending(path: UUID().uuidString)

  private var container: URL { root.appending(path: "container") }
  private var holding: URL { container.appending(path: "tmp/held") }

  private func makeRecordings() -> SharedRecordings {
    SharedRecordings(container: container, holding: holding)
  }

  /// Write a small file named `name` in the given directory below `root`.
  private func writeFile(_ name: String, in directory: String) throws -> URL {
    let parent = root.appending(path: directory)
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    let file = parent.appending(path: name)
    try Data(name.utf8).write(to: file)
    return file
  }

  private func exists(_ file: URL) -> Bool {
    FileManager.default.fileExists(atPath: file.path)
  }

  /// Guard against copies piling up unseen: the system never deletes what it
  /// delivers into the app's container, so the delivered copy is moved.
  @Test func movesACopyTheSystemDeliveredKeepingItsName() throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let delivered = try writeFile("memo.m4a", in: "container/Documents/Inbox")
    let recordings = makeRecordings()

    recordings.receive(delivered)

    let held = try #require(recordings.takeArrivals().first)
    #expect(held != delivered)
    #expect(held.lastPathComponent == "memo.m4a")
    #expect(try Data(contentsOf: held) == Data("memo.m4a".utf8))
    #expect(!exists(delivered))
  }

  /// Guard a person's own file: an original opened where it lies survives
  /// both the sharing and the clearing up, and its Transcription survives
  /// the original going away.
  @Test func copiesAnOriginalAndNeverDeletesIt() throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let original = try writeFile("memo.m4a", in: "elsewhere")
    let recordings = makeRecordings()

    recordings.receive(original)
    let held = try #require(recordings.takeArrivals().first)
    #expect(held != original)
    #expect(exists(held))

    recordings.discard(held)
    recordings.discard(original)
    #expect(!exists(held))
    #expect(exists(original))
  }

  /// Guard a launch by sharing: what arrives before the screen is there
  /// waits for it, in order, and is handed over once.
  @Test func handsOverArrivalsOnceInTheOrderTheyCame() throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let recordings = makeRecordings()
    recordings.receive(try writeFile("first.m4a", in: "container/Inbox"))
    recordings.receive(try writeFile("second.mp3", in: "container/Inbox"))

    #expect(
      recordings.takeArrivals().map(\.lastPathComponent) == ["first.m4a", "second.mp3"])
    #expect(recordings.takeArrivals().isEmpty)
  }

  /// Guard two Recordings that share a name, as voice messages often do:
  /// discarding one leaves the other to be transcribed.
  @Test func keepsRecordingsOfTheSameNameApart() throws {
    defer { try? FileManager.default.removeItem(at: root) }
    let recordings = makeRecordings()
    recordings.receive(try writeFile("audio.m4a", in: "elsewhere/one"))
    recordings.receive(try writeFile("audio.m4a", in: "elsewhere/two"))
    let held = recordings.takeArrivals()
    try #require(held.count == 2)

    recordings.discard(held[0])

    #expect(!exists(held[0]))
    #expect(exists(held[1]))
  }

  /// Guard against silence: a file that cannot be read is still handed over,
  /// so that its Transcription can fail in the usual words.
  @Test func stillHandsOverAFileThatCannotBeRead() {
    let missing = root.appending(path: "elsewhere/missing.m4a")
    let recordings = makeRecordings()

    recordings.receive(missing)

    #expect(recordings.takeArrivals() == [missing])
  }
}
