import Foundation

/// Read and write the words that a Tag holds, which help the Transcription of its Recordings.
///
/// They are typed and imported by the same rule: every line is one word or one phrase.
public enum TagWords {
  /// Words as they are written, for the person to see how that is done. Beside the names, it shows
  /// that a phrase is on one line.
  public static let example = "ביהולדר\nאינישיאטיב\nאלדריץ' בלאסט"

  /// Return the words in `text`, in order and each once, without blank lines and without the
  /// spaces around a line.
  public static func list(in text: String) -> [String] {
    unique(
      text.split(whereSeparator: \.isNewline).map { line in
        // Texts with Hebrew and English in them often have marks for their direction, which cannot
        // be seen, and would make two words of one.
        let visible = String(String.UnicodeScalarView(line.unicodeScalars.filter { !isHidden($0) }))
        return visible.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      })
  }

  /// Write `words` as the text that `list(in:)` reads.
  public static func text(of words: [String]) -> String { words.joined(separator: "\n") }

  /// Return the words in the text `file`, which the person may have picked from outside the app's
  /// sandbox.
  public static func list(inFile file: URL) throws(WordImportFailure) -> [String] {
    let isScoped = file.startAccessingSecurityScopedResource()
    defer {
      if isScoped { file.stopAccessingSecurityScopedResource() }
    }
    guard let data = try? Data(contentsOf: file), let text = text(in: data) else {
      throw .unreadable
    }
    let words = list(in: text)
    guard !words.isEmpty else { throw .noWords }
    return words
  }

  /// Return each of `words` once, where it came first, without empty ones.
  static func unique(_ words: [String]) -> [String] {
    var seen: Set<String> = []
    return words.filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  /// Read `data` as text, or return `nil` if it is something else.
  private static func text(in data: Data) -> String? {
    // Windows writes these two bytes before text that is not in UTF-8.
    let isUTF16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
    guard let text = String(data: data, encoding: isUTF16 ? .utf16 : .utf8) else { return nil }
    // Many other files can be read as text by accident, and have these in them.
    let isText = text.unicodeScalars.allSatisfy { scalar in
      scalar.properties.generalCategory != .control || scalar.properties.isWhitespace
    }
    return isText ? text : nil
  }

  /// Whether nothing is seen of `scalar`: the marks for the direction of text, and the one that
  /// some files begin with.
  private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF: true
    default: false
    }
  }
}

/// Why no words could be imported from a file, in the words shown for it.
public enum WordImportFailure: Error, Equatable, Sendable {
  case unreadable

  /// It is text, but has nothing in it but spaces and line breaks.
  case noWords

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .unreadable: "This file couldn't be read as text, so nothing was added."
    case .noWords: "There are no words in this file."
    }
  }
}
