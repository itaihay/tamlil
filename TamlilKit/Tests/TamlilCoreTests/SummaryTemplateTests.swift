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
      """, length: .byText)

  func prompt(_ text: String, description: String?, by template: SummaryTemplate) -> String {
    SummaryRequest(text: text, template: template, description: description).prompt
  }

  @Test func fillsInTheTextAndTheDescription() {
    #expect(
      prompt("שלום לכם", description: "ברכה", by: template)
        == "עד 100 מילים.\nהתיאור: ברכה\nשלום לכם")
  }

  @Test func leavesOutWhatIsAboutTheDescriptionWithoutOne() {
    #expect(prompt("שלום לכם", description: nil, by: template) == "עד 100 מילים.\nשלום לכם")
  }

  /// Guard texts that look like the template: nothing is filled in or left out in them.
  @Test func leavesWhatThePersonWroteAsItIs() {
    let text = "{התיאור} {אחר}\n[רק אם נכתב תיאור:]\nסוף"
    #expect(
      prompt(text, description: "{הטקסט}", by: template)
        == "עד 100 מילים.\nהתיאור: {הטקסט}\n\(text)")
  }

  /// Guard the lengths in the table that was agreed on with the template.
  @Test(arguments: [(600, 100), (601, 300), (7_500, 300), (7_501, 500)])
  func limitsTheLengthByTheWordsOfTheText(wordCount: Int, limit: Int) {
    let text = Array(repeating: "מילה", count: wordCount).joined(separator: "\n")
    #expect(prompt(text, description: nil, by: template).hasPrefix("עד \(limit) מילים."))
  }

  @Test func fillsInEveryPlaceOfTheRealTemplate() {
    let prompt = prompt("הטקסט עצמו", description: "פגישה", by: .current)
    #expect(prompt.contains("- אורך הסיכום כולו: עד 100 מילים."))
    #expect(prompt.contains("התיאור: פגישה\n"))
    #expect(prompt.hasSuffix("הטקסט:\nהטקסט עצמו"))
    #expect(!prompt.contains("{") && !prompt.contains("["))
  }

  @Test func fillsInEveryPlaceOfTheTemplateForNotes() {
    let prompt = prompt("הטקסט עצמו", description: "פגישה", by: .notes)
    #expect(prompt.contains("עד 250 מילים."))
    #expect(prompt.contains("התיאור: פגישה\n"))
    #expect(prompt.hasSuffix("הטקסט:\nהטקסט עצמו"))
    #expect(!prompt.contains("{") && !prompt.contains("["))
  }
}
