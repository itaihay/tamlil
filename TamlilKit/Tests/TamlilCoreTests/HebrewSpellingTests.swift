import Foundation
import Testing

@testable import TamlilCore

/// Specify which words of a Tag are written in Hebrew letters, and what of an answer is kept.
struct HebrewSpellingTests {
  /// Guard the person's own Hebrew words, which are left alone, also with English beside them.
  @Test func concernsOnlyLinesInEnglishLetters() {
    for line in ["fireball", "Baldur's Gate", "5e", "Café"] {
      #expect(HebrewSpelling.isNeeded(for: line), "\(line)")
    }
    let long = String(repeating: "word ", count: 30)
    for line in ["ביהולדר", "ה-NPC", "2024", "?!", "", long] {
      #expect(!HebrewSpelling.isNeeded(for: line), "\(line)")
    }
  }

  /// Guard what the model is asked, which has the word and no place left to fill.
  @Test func asksForTheOneLine() {
    let prompt = HebrewSpelling.request(for: "Magic {x} Missile").prompt
    #expect(prompt.contains("this term alone: \"Magic {x} Missile\""))
    #expect(!prompt.contains("{הטקסט}"))
  }

  /// Guard the answers that Gemma gave when it was tried: spellings are kept once each, without
  /// what is around them, and at most three.
  @Test(arguments: [
    ("פיירבול\nפיירבול\nפיירבול", ["פיירבול"]),
    ("אלדריץ' בלאסט\n\n אלדריטש  בלאסט \n", ["אלדריץ' בלאסט", "אלדריטש בלאסט"]),
    ("- הקס\n2. \"הקז\"\n* הקש.", ["הקס", "הקז", "הקש"]),
    ("א, ב, ג, ד", ["א", "ב", "ג"]),
    ("מג'יק מִיסייל", ["מג'יק מיסייל"]),
  ])
  func keepsTheSpellingsInAnAnswer(_ answer: String, _ spellings: [String]) {
    #expect(HebrewSpelling.list(in: answer, for: "Eldritch Blast") == spellings)
  }

  /// Guard against what is no spelling, some of which Gemma gave too.
  @Test(arguments: [
    "", "Beholder", "בэг אוף הולדינג", "וואטרה딥", "fireball: פיירבול", "123", "'",
    "כך כותבים את המילה הזאת בעברית לפי הצליל שלה, ואפשר גם אחרת לגמרי",
  ])
  func dropsWhatIsNoSpelling(_ answer: String) {
    let kept = HebrewSpelling.list(in: answer, for: "hex")
    #expect(kept.isEmpty, "\(kept)")
  }
}
