import Foundation

/// Say how a word in English letters is written in Hebrew ones by its sound, which is how the
/// speech model writes it.
///
/// A `SummaryWriter` is asked for that, since the language model is the one thing on the phone
/// that can tell.
public enum HebrewSpelling {
  /// The most that are kept of one line, since a word can be written in more than one way.
  static let most = 3

  /// The most characters of a line that is taken for a word or a phrase.
  static let longestLine = 100

  /// Whether `line`, one of the words of a Tag, is in English letters and so has to be written in
  /// Hebrew ones. One with any Hebrew letter in it is as the person wants it.
  public static func isNeeded(for line: String) -> Bool {
    line.count <= longestLine && !line.unicodeScalars.contains(where: isHebrew)
      && line.unicodeScalars.contains { $0.isASCII && $0.properties.isAlphabetic }
  }

  /// Return what a writer is asked for `line`.
  static func request(for line: String) -> SummaryRequest {
    SummaryRequest(text: line, template: .spelling)
  }

  /// Return the spellings of `line` in the `answer` of a writer, without any that cannot be one:
  /// those that have other letters than Hebrew ones, or are far longer than the line.
  static func list(in answer: String, for line: String) -> [String] {
    // The letters of an abbreviation are written by their names, as in "אן פי סי" for NPC.
    let longest = 2 * line.count + 8
    let spellings = answer.split { $0.isNewline || $0 == "," }.map { plain(String($0)) }
      .filter { $0.count <= longest && isSpelling($0) }
    return Array(TagWords.unique(spellings).prefix(most))
  }

  /// Return `written` without what a model puts around a word: the mark of a list, quotation marks
  /// and a full stop. Vowel points are left out too, since the speech model writes none.
  private static func plain(_ written: String) -> String {
    let withoutMark = written.replacing(#/^\s*(?:[-*•]|\d+[.)])\s+/#, with: "")
    let scalars = withoutMark.precomposedStringWithCanonicalMapping.unicodeScalars
      .filter { !WordForms.isPoint($0) }
    return String(String.UnicodeScalarView(scalars))
      .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”„*.").union(.whitespaces))
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  private static func isSpelling(_ text: String) -> Bool {
    let scalars = text.unicodeScalars
    return scalars.contains(where: isHebrew)
      && scalars.allSatisfy {
        isHebrew($0) || ("0"..."9").contains($0) || " '\"-׳״־’".unicodeScalars.contains($0)
      }
  }

  private static func isHebrew(_ scalar: Unicode.Scalar) -> Bool { ("א"..."ת").contains(scalar) }
}

extension SummaryTemplate {
  /// What a line in English letters is written in Hebrew ones by. With the examples in a list,
  /// Gemma 4 E2B repeated them in its answers, and asked for no vowel points and for spellings
  /// that differ, Gemma 4 E4B doubled letters.
  static let spelling = SummaryTemplate(
    id: "spelling-1",
    instructions: """
      Transliterate an English term into Hebrew letters, by how it sounds, the way Israelis write English words they use in Hebrew speech. Never translate the meaning.

      For example, "marketing" is written מרקטינג or מארקטינג, "Wild Shape" is written ווילד שייפ, "gym" is written ג'ים, and "chat" is written צ'אט.

      Answer for this term alone: "{הטקסט}"
      Write one to three spellings of it, the most common first, each on its own line, with nothing else.
      """,
    length: .fixed(30))
}
