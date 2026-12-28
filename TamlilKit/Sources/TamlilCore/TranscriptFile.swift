import Foundation

/// Hold the text of a Transcript that is to leave Tamlil as a TXT file.
public struct TranscriptFile: Equatable, Sendable {
  /// What the file is called, with its extension.
  public let name: String

  public let text: String

  /// Prepare a file with `text`, named after the Recording called `recordingName`.
  public init(recordingName: String, text: String) {
    name = Self.stem(for: recordingName) + ".txt"
    self.text = text
  }

  /// What is in the file: the text in UTF-8, after the mark that says so. Without the mark some
  /// apps take the text for another encoding, and show Hebrew as other letters.
  public var contents: Data { Data("\u{FEFF}\(text)".utf8) }

  /// Write the file into `folder`, which is made if it is not there and is for such files alone:
  /// the ones before it are removed, for no text to stay behind there.
  ///
  /// - Returns: Where the file is.
  public func write(in folder: URL) throws -> URL {
    let files = FileManager.default
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let place = folder.appendingPathComponent(name, isDirectory: false)
    // One of the same name is replaced in one go, since the app it was given to may still be
    // reading it.
    for old in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    where old.lastPathComponent != name {
      try? files.removeItem(at: old)
    }
    try contents.write(to: place, options: .atomic)
    return place
  }

  /// Return `recordingName` as a file may be called, without an extension.
  private static func stem(for recordingName: String) -> String {
    let forbidden = CharacterSet(charactersIn: "/:\\").union(.newlines)
    // Not `controlCharacters`, which has the marks inside an emoji and those of the direction
    // of Hebrew too.
    let allowed = recordingName.unicodeScalars.map {
      forbidden.contains($0) || $0.properties.generalCategory == .control ? "-" : String($0)
    }.joined()
    // A dot at the start would hide the file.
    var stem = allowed.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces))
    // A file name may have 255 bytes, of which a Hebrew letter takes two.
    while stem.utf8.count > 200 { stem.removeLast() }
    return stem.isEmpty ? "Transcript" : stem
  }
}
