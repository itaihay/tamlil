import Testing

import TamlilCore

/// Specify how the speech a recognizer heard between two pauses becomes a
/// Segment.
@Suite struct SegmentTests {
  /// Guard that times count from the start of the Recording, although the
  /// recognizer restarts its token times at zero after every pause.
  @Test func spansFromTheFirstTokenToTheLastMeasuredFromTheStartOfTheRecording() throws {
    let segment = try #require(
      Segment(
        text: " מה שלומך?", tokens: [" מה", " שלו", "מך", "?"],
        tokenTimes: [0.5, 0.75, 1.25, 2], offset: 20))

    #expect(segment.start == 20.5)
    #expect(segment.end == 22)
    #expect(segment.text == "מה שלומך?")
  }

  /// Guard the time that stands beside a line: no brackets, and hours only once
  /// there are any.
  @Test(arguments: [(3.9, "0:03"), (740, "12:20"), (3765, "1:02:45")])
  func writesOutWhenItStarts(start: Double, text: String) {
    #expect(Segment(start: start, end: start + 1, text: "שלום").startText == text)
  }

  /// Guard against empty lines in a Transcript: a pause that follows only
  /// silence ends no Segment.
  @Test func isAbsentWhenNothingWasSaid() {
    #expect(Segment(text: " ", tokens: [], tokenTimes: [], offset: 20) == nil)
  }

  /// Guard what Speaker Detection splits a Segment by: each word has the time
  /// of its first token, counted from the start of the Recording, and brings
  /// its punctuation along.
  @Test func timesEachWordByItsFirstToken() throws {
    let segment = try #require(
      Segment(
        text: " שלום, מה שלומך?", tokens: [" של", "ום", ",", " מה", " שלו", "מך", "?"],
        tokenTimes: [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], offset: 20))

    #expect(
      segment.words == [
        Word(start: 20.5, text: "שלום,"),
        Word(start: 21.25, text: " מה"),
        Word(start: 21.5, text: " שלומך?"),
      ])
  }

  /// The tokens of a Segment, and the words they make. The type is written out
  /// because the compiler takes too long to work it out.
  static let divisions: [([String], [String])] = [
    ([" שלום", " -", " מה", " שלומך?"], ["שלום -", " מה", " שלומך?"]),
    ([" -", " שלום", " לך"], ["- שלום", " לך"]),
    ([" \"", "שלום", "\"", " לך"], ["\"שלום\"", " לך"]),
    ([" -", " -"], ["- -"]),
    ([" ה", "-", "5", "%", " +", " 3"], ["ה-5%", " +", " 3"]),
    (["לום", "  לך", " "], ["לום", "  לך"]),
    ([" ", "ש", "לום לך", " ", "מה"], ["שלום", " לך", " מה"]),
  ]

  /// Guard the promise that no word is lost or changed: whatever the spacing
  /// and the punctuation, the words put together are the text.
  @Test(arguments: divisions)
  func dividesTheTextIntoWords(tokens: [String], words: [String]) throws {
    let segment = try #require(
      Segment(
        text: tokens.joined(), tokens: tokens, tokenTimes: tokens.indices.map(Double.init),
        offset: 0))

    #expect(segment.words?.map(\.text) == words)
    #expect(segment.words?.map(\.text).joined() == segment.text)
  }

  /// Guard the time of a word whose space the engine reports as a token of its
  /// own: the word begins with its first letter.
  @Test func timesAWordAfterASpaceThatIsATokenOfItsOwn() throws {
    let segment = try #require(
      Segment(
        text: "מה שלומך", tokens: ["מה", " ", "שלומך"], tokenTimes: [0.5, 1, 1.5], offset: 0))

    #expect(segment.words?.map(\.start) == [0.5, 1.5])
  }

  /// Guard words with a rare letter, which the engine reports as single bytes
  /// in the tokens and as the letter in the text.
  @Test func timesWordsWhoseLettersAreSplitBetweenTokens() throws {
    let segment = try #require(
      Segment(
        text: " é מה", tokens: [" ", "<0xC3>", "<0xA9>", " מה"], tokenTimes: [0, 1, 2, 3],
        offset: 0))

    #expect(segment.words == [Word(start: 1, text: "é"), Word(start: 3, text: " מה")])
  }

  /// Guard against times given to the wrong words: when the tokens do not
  /// account for the text, the text is kept and the times are not known.
  @Test func hasNoWordTimesWhenTheTokensDoNotFitTheText() throws {
    let segment = try #require(
      Segment(text: "מה שלומך", tokens: ["מהשלומך"], tokenTimes: [0.5], offset: 0))

    #expect(segment.text == "מה שלומך")
    #expect(segment.words == nil)
  }
}
