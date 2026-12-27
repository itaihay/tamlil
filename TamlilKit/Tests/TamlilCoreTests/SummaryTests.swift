import Foundation
import TamlilCore
import Testing

/// Specify how what a language model wrote is taken apart for a page, and put together for
/// other apps.
struct SummaryTests {
  func summary(_ text: String) -> Summary {
    Summary(
      text: text, model: ModelID(repository: "owner/writer", commit: "1", variant: "q4"),
      template: "test", description: nil, dateMade: Date(timeIntervalSince1970: 0))
  }

  @Test func tellsHeadingsItemsAndSentencesApart() {
    let summary = summary("## תקציר\nנקבע תאריך.\n\n## משימות\n- דנה: להזמין אולם.\n* יואב: לאשר.")

    #expect(
      summary.elements == [
        .heading("תקציר"), .paragraph("נקבע תאריך."), .heading("משימות"),
        .item("דנה: להזמין אולם."), .item("יואב: לאשר."),
      ])
  }

  /// Guard against taking a sentence for something else by a mark within it or a mark that
  /// has no space after it.
  @Test func leavesMarksInSentencesAlone() {
    #expect(
      summary("#5 בתור\n-10 מעלות\nא - ב").elements
        == [.paragraph("#5 בתור"), .paragraph("-10 מעלות"), .paragraph("א - ב")])
  }

  /// Guard the end of a Summary that is still being written: a mark is not shown before
  /// there is anything after it.
  @Test(arguments: ["#", "##", "-", "*", "- "])
  func leavesOutAMarkWithNothingAfterItYet(_ mark: String) {
    #expect(Summary.elements(of: "נקבע תאריך.\n\(mark)") == [.paragraph("נקבע תאריך.")])
  }

  /// Guard what Copy and Share give: no marks that only a model needs.
  @Test func isPlainTextForOtherApps() {
    let summary = summary(
      "## תקציר\nנקבע תאריך.\n## משימות\n\n* דנה: להזמין אולם.\n- יואב: לאשר.\n")

    #expect(
      summary.plainText
        == "תקציר\nנקבע תאריך.\n\nמשימות\n- דנה: להזמין אולם.\n- יואב: לאשר.")
  }
}
