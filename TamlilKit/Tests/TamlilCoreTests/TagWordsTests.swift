import Foundation
import Testing

@testable import TamlilCore

/// Specify how the words of a Tag are read from what is typed or imported.
@Suite struct TagWordsTests {
  /// Guard the rule: one word or phrase on each line, and nothing that cannot be seen makes two of
  /// one.
  @Test(arguments: [
    ("", []),
    (" \n\t\n", []),
    ("ביהולדר\nאלדריץ' בלאסט", ["ביהולדר", "אלדריץ' בלאסט"]),
    ("  ביהולדר \r\n\r\n\tאלדריץ'   בלאסט\r\n", ["ביהולדר", "אלדריץ' בלאסט"]),
    ("ב\nא\nב\n א", ["ב", "א"]),
    ("\u{FEFF}ביהולדר\n\u{200F}ביהולדר\u{200E}", ["ביהולדר"]),
    ("Beholder\nתקציב 2026", ["Beholder", "תקציב 2026"]),
  ])
  func readsOneWordOrPhraseFromEachLine(_ text: String, _ words: [String]) {
    #expect(TagWords.list(in: text) == words)
    #expect(TagWords.list(in: TagWords.text(of: words)) == words)
  }

  private func write(_ data: Data) throws -> URL {
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
    try data.write(to: file)
    return file
  }

  /// Guard the encodings that text files come in.
  @Test func importsTextInTheUsualEncodings() throws {
    let text = "ביהולדר\r\nאינישיאטיב"
    let utf16 = Data([0xFF, 0xFE]) + (try #require(text.data(using: .utf16LittleEndian)))
    for data in [Data(text.utf8), Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8), utf16] {
      let file = try write(data)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(try TagWords.list(inFile: file) == ["ביהולדר", "אינישיאטיב"])
    }
  }

  /// Guard the sentence for a file that is no text, or has nothing in it.
  @Test func saysWhyAFileCannotBeImported() throws {
    let cases: [(Data, WordImportFailure)] = [
      (Data([0xE1, 0xE9, 0xE4]), .unreadable), (Data([0x50, 0x4B, 0x03, 0x04, 0x00]), .unreadable),
      (Data(" \n".utf8), .noWords),
    ]
    for (data, failure) in cases {
      let file = try write(data)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(throws: failure) { try TagWords.list(inFile: file) }
    }
    #expect(throws: WordImportFailure.unreadable) {
      try TagWords.list(inFile: URL(filePath: "/nowhere.txt"))
    }
  }
}

/// Specify in which forms words are listened for.
@Suite struct WordFormsTests {
  private let alphabet = Set("אבגדהוזחטיכלמנסעפצקרשתםןץףך'\"-ABC25".unicodeScalars)

  /// Guard the help for Hebrew words after what is written as one with them.
  @Test func putsEachPrefixBeforeAHebrewWord() {
    #expect(
      WordForms.all(of: ["קוסם"], in: alphabet)
        == ["קוסם", "הקוסם", "וקוסם", "בקוסם", "לקוסם", "מקוסם", "שקוסם", "והקוסם"])
    #expect(WordForms.all(of: ["ABC", "25"], in: alphabet) == ["ABC", "25"])
  }

  /// Guard the rest of the words against one that the model cannot write, with which the engine
  /// would leave out all of them.
  @Test(arguments: [
    ("שָׁלוֹם", "שלום"), ("אלדריץ׳ בלאסט", "אלדריץ' בלאסט"), ("צה״ל", "צה\"ל"),
    ("תל־אביב", "תל-אביב"), ("קרב/קסם: #2 @", "קרב קסם 2"), ("דרקון 🐉", "דרקון"),
    ("魔法", nil), ("beholder", nil), ("-", nil), ("", nil),
  ])
  func writesOnlyWhatTheModelCanWrite(_ word: String, _ written: String?) {
    #expect(WordForms.all(of: [word], in: alphabet).first == written)
  }
}
