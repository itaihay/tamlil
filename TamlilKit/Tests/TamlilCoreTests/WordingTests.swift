import Foundation
import Testing

import TamlilCore

/// Specify how dates are written out, whatever the phone is set to, and what a search
/// that found nothing advises.
@Suite struct WordingTests {
  /// A calendar whose days begin when they do in Jerusalem, whatever the machine
  /// that runs the test is set to.
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
    return calendar
  }()

  private func date(
    _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0
  ) -> Date {
    calendar.date(
      from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
  }

  /// Write `date` as a phone set to English and a clock of 24 hours does.
  private func text(_ date: Date, now: Date, locale: String = "en_GB") -> String {
    dateText(date, now: now, calendar: calendar, locale: Locale(identifier: locale))
  }

  /// Guard the two days that have a word, which end at midnight and not after a
  /// number of hours.
  @Test func writesTodayAndYesterdayWithTheTime() {
    let now = date(2026, 12, 26, 12, 30)

    #expect(text(date(2026, 12, 26, 11, 14), now: now) == "Today, 11:14")
    #expect(text(date(2026, 12, 26, 0, 0), now: now) == "Today, 00:00")
    #expect(text(date(2026, 12, 25, 23, 59), now: now) == "Yesterday, 23:59")
    #expect(text(date(2026, 12, 25, 17, 30), now: now) == "Yesterday, 17:30")
  }

  /// Guard what older dates leave out: the time, and this year.
  @Test func writesAnOlderDateWithTheYearOnlyWhenItIsAnother() {
    let now = date(2026, 12, 26)

    #expect(text(date(2026, 12, 24, 23, 59), now: now, locale: "en_US") == "Dec 24")
    #expect(text(date(2026, 1, 1), now: now, locale: "en_US") == "Jan 1")
    #expect(text(date(2025, 12, 31), now: now, locale: "en_US") == "Dec 31, 2025")
    #expect(text(date(2026, 12, 21), now: now) == "21 Dec")
  }

  /// Guard the turn of the year, when yesterday is in the last one.
  @Test func writesYesterdayAsSuchOnTheFirstDayOfAYear() {
    let now = date(2027, 1, 1, 8, 0)

    #expect(text(date(2026, 12, 31, 17, 30), now: now) == "Yesterday, 17:30")
    #expect(text(date(2026, 12, 30), now: now, locale: "en_US") == "Dec 30, 2026")
  }

  /// Guard a phone whose clock was set back since: no word fits a day to come.
  @Test func writesADateToComeAsADate() {
    #expect(
      text(date(2026, 12, 27), now: date(2026, 12, 26), locale: "en_US") == "Dec 27")
  }

  /// Guard the way on from a search that found nothing: what narrowed it is named only
  /// when something did, and with the way out of it.
  @Test func advisesOnASearchThatFoundNothing() {
    #expect(
      SearchScope.library.nothingFoundAdvice == "Check the spelling, or try fewer words.")
    #expect(
      SearchScope.folder.nothingFoundAdvice
        == "Check the spelling, or try fewer words. Only this folder was searched. To search "
        + "everything, go back to the Library.")
    #expect(
      SearchScope.pickedTags.nothingFoundAdvice
        == "Check the spelling, or try fewer words. Only recordings with the picked tags were "
        + "searched. To search the others too, tap a picked tag to drop it.")
  }
}
