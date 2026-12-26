import Foundation
import TamlilCore
import Testing

/// Specify how dates and lengths are written out, whatever the phone is set to, and what
/// a search that found nothing advises.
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

  /// Guard the line below a name, which leaves out what is not known, and in which a Hebrew
  /// name cannot mix with the rest.
  @Test func writesWhatIsKnownOfARecordingOnOneLine() {
    let now = date(2026, 12, 26)
    func text(length: TimeInterval?, folderName: String? = nil) -> String {
      addedText(
        date(2026, 12, 21), length: length, folderName: folderName, now: now,
        calendar: calendar, locale: Locale(identifier: "en_US"))
    }

    #expect(text(length: nil) == "Dec 21")
    #expect(text(length: 180) == "Dec 21\u{A0}· 3\u{A0}min")
    #expect(
      text(length: 180, folderName: "עבודה")
        == "Dec 21\u{A0}· 3\u{A0}min\u{A0}· \u{2068}עבודה\u{2069}")
    #expect(text(length: nil, folderName: "Work") == "Dec 21\u{A0}· \u{2068}Work\u{2069}")
  }

  /// Guard the mark of a line still being spoken against four dots in a row.
  @Test func endsALineThatIsStillBeingSpokenInAnEllipsis() {
    #expect(unfinishedText("בוקר טוב") == "בוקר טוב…")
    #expect(unfinishedText("בוקר טוב.") == "בוקר טוב…")
    #expect(unfinishedText("מה שלומך?") == "מה שלומך?…")
  }

  /// Guard a phone whose clock was set back since: no word fits a day to come.
  @Test func writesADateToComeAsADate() {
    #expect(
      text(date(2026, 12, 27), now: date(2026, 12, 26), locale: "en_US") == "Dec 27")
  }

  /// Guard the unit each length is told in: seconds only for what is shorter than a
  /// minute, and hours as soon as there is one.
  @Test func writesALengthInTheUnitsThatTellIt() {
    #expect(lengthText(8) == "8\u{A0}sec")
    #expect(lengthText(180) == "3\u{A0}min")
    #expect(lengthText(2520) == "42\u{A0}min")
    #expect(lengthText(5280) == "1\u{A0}hr\u{A0}28\u{A0}min")
    #expect(lengthText(7200) == "2\u{A0}hr")
  }

  /// Guard the edges, where rounding could write "60 sec", "60 min" or nothing at all.
  @Test func roundsALengthToTheNearestUnit() {
    #expect(lengthText(0.2) == "1\u{A0}sec")
    #expect(lengthText(59.4) == "59\u{A0}sec")
    #expect(lengthText(59.6) == "1\u{A0}min")
    #expect(lengthText(89) == "1\u{A0}min")
    #expect(lengthText(100) == "2\u{A0}min")
    #expect(lengthText(3569) == "59\u{A0}min")
    #expect(lengthText(3590) == "1\u{A0}hr")
  }

  /// Guard what is known of a Recording where it needs a second line: a number stays with
  /// its unit, and the dot at the end of the line before.
  @Test func breaksBetweenWhatIsKnownAndNotInsideIt() {
    let details = ["Dec 21", lengthText(7_800)].joined(separator: detailSeparator)
    #expect(details.split(separator: " ") == ["Dec", "21\u{A0}·", "2\u{A0}hr\u{A0}10\u{A0}min"])
  }

  /// Guard the size of a file as Files tells it, in units of a thousand, with a decimal
  /// only where it says something.
  @Test func writesASizeInTheUnitsThatTellIt() {
    #expect(sizeText(12) == "1\u{A0}KB")
    #expect(sizeText(847_300) == "847\u{A0}KB")
    #expect(sizeText(999_600) == "1\u{A0}MB")
    #expect(sizeText(19_640_000) == "19.6\u{A0}MB")
    #expect(sizeText(20_010_000) == "20\u{A0}MB")
    #expect(sizeText(999_960_000) == "1\u{A0}GB")
    #expect(sizeText(1_430_000_000) == "1.4\u{A0}GB")
  }

  /// Guard what is said of the wait: how many come first, and not a word when none does.
  @Test func saysHowManyRecordingsAreAhead() {
    #expect(keepingText(ahead: 0) == "Tamlil keeps its own copy.")
    #expect(
      keepingText(ahead: 1) == "Tamlil keeps its own copy. 1 recording is ahead of this one.")
    #expect(
      keepingText(ahead: 2) == "Tamlil keeps its own copy. 2 recordings are ahead of this one.")
  }

  /// Guard the name its Entry goes by, which is told when it is not the file's, or the
  /// person would look for it in vain.
  @Test func saysUnderWhichNameAFileIsAlreadySaved() {
    #expect(
      alreadySavedText("memo", as: "memo") == "\(quoted("memo")) is already in the Library.")
    #expect(
      alreadySavedText("memo", as: "Team meeting")
        == "\(quoted("memo")) is already in the Library, as \(quoted("Team meeting")).")
  }

  /// Guard a sentence that begins with a Hebrew name against being laid out from right to
  /// left, and a name in two languages against being mixed up with the words around it. The
  /// marks that keep it apart are not shown.
  @Test func keepsANameApartFromItsSentence() {
    #expect(quoted("ישיבה 3") == "“\u{2068}ישיבה 3\u{2069}”")
    #expect(
      FolderFailure.namesTaken(["א", "B"]).message
        == "There are already folders with these names in that place: \(quoted("א")), "
        + "\(quoted("B")).")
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
