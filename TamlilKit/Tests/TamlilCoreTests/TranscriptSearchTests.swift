import TamlilCore
import Testing

/// Specify the search in an open Transcript whose lines change under it.
@Suite struct TranscriptSearchTests {
  private let whole = [
    SpokenLine(start: 0, text: "כמה זמן נוסעים? בערך שעה."),
    SpokenLine(start: 9, text: "שעה זה הרבה זמן"),
  ]

  /// The same with the first Segment split between two Speakers.
  private let split = [
    SpokenLine(start: 0, speaker: Speaker(voice: 0, number: 1), text: "כמה זמן נוסעים?"),
    SpokenLine(start: 4, speaker: Speaker(voice: 1, number: 2), text: "בערך שעה."),
    SpokenLine(start: 9, speaker: Speaker(voice: 0, number: 1), text: "שעה זה הרבה זמן"),
  ]

  /// Return what `search` highlights in each of `lines`.
  private func highlighted(_ search: TranscriptSearch, in lines: [SpokenLine]) -> [[String]] {
    lines.enumerated().map { index, line in
      search.highlights(in: line, at: index).ranges.map { String(line.text[$0]) }
    }
  }

  /// Guard the Match that the person has got to, whichever way the lines change.
  @Test func staysAtItsMatchWhenLinesAreSplitAndJoined() {
    var search = TranscriptSearch(whole, typed: "שעה")
    search.move(by: 1)
    #expect(search.currentStart?.line == 1)

    search.search(in: split)
    #expect(search.summary == "2 of 2")
    #expect(search.currentStart?.line == 2)
    #expect(highlighted(search, in: split) == [[], ["שעה"], ["שעה"]])
    #expect(search.highlights(in: split[1], at: 1).current == nil)
    #expect(search.highlights(in: split[2], at: 2).current == 0)

    search.move(by: 1)
    #expect(search.currentStart?.line == 1)
    search.search(in: whole)
    #expect(search.summary == "1 of 2")
    #expect(search.currentStart?.line == 0)
    #expect(highlighted(search, in: whole) == [["שעה"], ["שעה"]])
  }

  /// Guard a phrase that was found in the Library, and now runs from one line into the next.
  @Test func findsAPhraseAcrossASplit() {
    let search = TranscriptSearch(split, typed: "נוסעים בערך")
    #expect(search.summary == "1 of 1")
    #expect(search.currentStart?.line == 0)
    #expect(highlighted(search, in: split) == [["נוסעים"], ["בערך"], []])
    #expect(search.highlights(in: split[1], at: 1).current == 0)
  }

  /// Guard the moment in which the page has new lines and the search the old ones: where words
  /// are in one text may be outside another.
  @Test func highlightsNothingInLinesItDidNotSearch() {
    let search = TranscriptSearch(whole, typed: "שעה")
    #expect(highlighted(search, in: split) == [[], [], []])
    #expect(highlighted(search, in: whole) == [["שעה"], ["שעה"]])
  }

  @Test func goesToTheFirstMatchOfOtherWords() {
    var search = TranscriptSearch(split, typed: "שעה")
    search.move(by: 1)
    search.typed = "זמן"
    #expect(search.summary == "1 of 2")
    #expect(search.currentStart?.line == 0)
    search.typed = "אוטובוס"
    #expect(search.summary == "No matches")
    #expect(search.currentStart == nil)
    search.typed = ""
    #expect(search.summary == nil)
  }
}
