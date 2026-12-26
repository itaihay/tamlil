import Foundation
import TamlilCore

/// Write the same made-up Summary of everything, until there is a language model to write
/// real ones (#93). The app must not be released with it.
struct StandInWriter: SummaryWriter {
  let model = ModelID(repository: "tamlil/stand-in", commit: "0", variant: "none")

  func write(
    _ request: SummaryRequest, reading report: @Sendable (Double) -> Void
  ) async throws -> String {
    for step in 1...20 {
      try await Task.sleep(for: .milliseconds(300))
      report(Double(step) / 20)
    }
    return """
      ## תקציר
      זהו סיכום לדוגמה, שלא נכתב מתוך ההקלטה. מודל אמיתי יחליף אותו.

      ## עיקרי הדברים
      - נרשמו 140 איש לכנס הלקוחות, יותר מהצפוי.
      - הצעת הקייטרינג החדשה גבוהה ב-15 אחוז מהראשונה.

      ## החלטות
      - הכנס יתקיים ב-12 במרץ באולם הגדול.

      ## משימות
      - דנה: לבקש הצעת קייטרינג נוספת עד יום חמישי.

      ## שאלות פתוחות
      - מי ינחה את הפאנל?
      """
  }
}
