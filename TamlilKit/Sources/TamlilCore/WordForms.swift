import Foundation

/// Write the words that help a Transcription in the forms in which they are listened for.
public enum WordForms {
  /// What Hebrew writes as one with the word after it. The speech model divides a word with one of
  /// these into other pieces than the word alone, so that would not be helped by the word.
  private static let prefixes = ["ה", "ו", "ב", "ל", "מ", "ש", "וה"]

  /// These mean something else to the engine where a word has them.
  private static let reserved: Set<Unicode.Scalar> = ["/", ":", "#", "@", "\u{2581}"]

  /// Return `words`, and every Hebrew one with each prefix as well, in the letters of `alphabet`,
  /// which are those that the speech model writes.
  ///
  /// One letter that it doesn't have would take the help from all of them. So points are left out,
  /// marks that only look different are replaced, and anything else is a space.
  public static func all(of words: [String], in alphabet: Set<Unicode.Scalar>) -> [String] {
    TagWords.unique(
      words.flatMap { word -> [String] in
        let written = written(word, in: alphabet)
        guard let first = written.unicodeScalars.first,
          written.contains(where: { $0.isLetter || $0.isNumber })
        else { return [] }
        return [written] + (isHebrew(first) ? prefixes.map { $0 + written } : [])
      })
  }

  private static func written(_ word: String, in alphabet: Set<Unicode.Scalar>) -> String {
    var scalars = String.UnicodeScalarView()
    // This also takes apart the letters that have a point in them.
    for scalar in word.precomposedStringWithCanonicalMapping.unicodeScalars where !isPoint(scalar) {
      let plain = plain(scalar)
      scalars.append(alphabet.contains(plain) && !reserved.contains(plain) ? plain : " ")
    }
    return String(scalars).split(separator: " ").joined(separator: " ")
  }

  private static func isHebrew(_ scalar: Unicode.Scalar) -> Bool {
    ("א"..."ת").contains(scalar)
  }

  /// Whether it is a vowel point or an accent, which stand with a Hebrew letter.
  private static func isPoint(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x0591...0x05BD, 0x05BF, 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7: true
    default: false
    }
  }

  /// Return the mark that is typed most for one that looks like it.
  private static func plain(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
    switch scalar {
    case "׳", "’", "‘": "'"
    case "״", "“", "”", "„": "\""
    case "־", "–", "‑": "-"
    default: scalar
    }
  }
}
