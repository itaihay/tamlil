import Foundation
import Testing

@testable import TamlilCore

/// Specify what a language model is given to write a Summary by.
///
/// The template of these tests is short. The real one is only checked for what the app
/// fills in, since its words are Itai's choice.
struct SummaryTemplateTests {
  let template = SummaryTemplate(
    id: "test",
    instructions: """
      עד {מספר המילים} מילים.
      [רק אם נכתב תיאור:]
      התיאור: {התיאור}
      [סוף החלק של התיאור]
      {הטקסט}
      """)

  @Test func fillsInTheTextAndTheDescription() {
    #expect(
      template.prompt(for: "שלום לכם", description: "ברכה")
        == "עד 100 מילים.\nהתיאור: ברכה\nשלום לכם")
  }

  @Test func leavesOutWhatIsAboutTheDescriptionWithoutOne() {
    #expect(template.prompt(for: "שלום לכם", description: nil) == "עד 100 מילים.\nשלום לכם")
  }

  /// Guard texts that look like the template: nothing is filled in or left out in them.
  @Test func leavesWhatThePersonWroteAsItIs() {
    let text = "{התיאור} {אחר}\n[רק אם נכתב תיאור:]\nסוף"
    #expect(
      template.prompt(for: text, description: "{הטקסט}")
        == "עד 100 מילים.\nהתיאור: {הטקסט}\n\(text)")
  }

  /// Guard the lengths in the table that was agreed on with the template.
  @Test(arguments: [(600, 100), (601, 300), (7_500, 300), (7_501, 500)])
  func limitsTheLengthByTheWordsOfTheText(wordCount: Int, limit: Int) {
    let text = Array(repeating: "מילה", count: wordCount).joined(separator: "\n")
    #expect(template.prompt(for: text, description: nil).hasPrefix("עד \(limit) מילים."))
  }

  @Test func fillsInEveryPlaceOfTheRealTemplate() {
    let prompt = SummaryTemplate.current.prompt(for: "הטקסט עצמו", description: "פגישה")
    #expect(prompt.contains("- אורך הסיכום כולו: עד 100 מילים."))
    #expect(prompt.contains("התיאור: פגישה\n"))
    #expect(prompt.hasSuffix("הטקסט:\nהטקסט עצמו"))
    #expect(!prompt.contains("{") && !prompt.contains("["))
  }
}
