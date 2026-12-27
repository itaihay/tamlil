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

  /// Guard that the lists may grow with the Summary.
  @Test(arguments: [(600, 5), (601, 15), (7_501, 25)])
  func limitsTheLinesByTheLength(wordCount: Int, limit: Int) {
    let template = SummaryTemplate(
      id: "test", instructions: "עד {מספר השורות} שורות.\n{הטקסט}", length: .byText)
    let text = Array(repeating: "מילה", count: wordCount).joined(separator: "\n")
    #expect(prompt(text, description: nil, by: template).hasPrefix("עד \(limit) שורות."))
  }

  @Test func fillsInEveryPlaceOfTheRealTemplate() {
    let prompt = prompt("הטקסט עצמו", description: "פגישה", by: .current)
    #expect(prompt.contains("- אורך הסיכום כולו: עד 100 מילים, ועד 5 שורות"))
    #expect(prompt.contains("התיאור: פגישה\n"))
    #expect(prompt.contains("<טקסט>\nהטקסט עצמו\n</טקסט>"))
    #expect(!prompt.contains("{") && !prompt.contains("["))
  }

  @Test func fillsInEveryPlaceOfTheShortTemplate() {
    let prompt = prompt("הטקסט עצמו", description: "פגישה", by: .short)
    #expect(prompt.contains("- לא יותר מ־5 שורות"))
    #expect(prompt.contains("לא יותר מ־100 מילים"))
    #expect(prompt.contains("מי שביקש את הסיכום: פגישה\n"))
    #expect(prompt.contains("<טקסט>\nהטקסט עצמו\n</טקסט>"))
    #expect(!prompt.contains("{") && !prompt.contains("["))
  }

  @Test func fillsInEveryPlaceOfTheTemplateForNotes() {
    #expect(prompt("הטקסט עצמו", description: nil, by: .notes).contains("עד 250 מילים."))
    for template in [SummaryTemplates.standard.notes, SummaryTemplates.short.notes] {
      let prompt = prompt("הטקסט עצמו", description: "פגישה", by: template)
      #expect(prompt.contains("התיאור: פגישה\n"))
      #expect(prompt.contains("<טקסט>\nהטקסט עצמו\n</טקסט>"))
      #expect(!prompt.contains("{") && !prompt.contains("["))
    }
  }
}
