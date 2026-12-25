import Testing

import TamlilCore

/// Specify where a search finds what was typed, in a Transcript and in a name.
@Suite struct MatchTests {
  /// Return what each Match covers in a Transcript of these `lines`, as the
  /// text found in each Segment it touches.
  private func found(_ typed: String, in lines: String...) throws -> [[Int: String]] {
    let transcript = Transcript(
      segments: lines.enumerated().map {
        Segment(start: Double($0.offset), end: Double($0.offset) + 1, text: $0.element)
      })
    let words = try #require(SearchWords(typed))
    return SearchableTranscript(transcript).matches(of: words).map { match in
      Dictionary(
        uniqueKeysWithValues: match.parts.map {
          ($0.segment, String(transcript.segments[$0.segment].text[$0.range]))
        })
    }
  }

  // MARK: Inside a word

  /// Guard prefixes, which Hebrew writes as part of the word, and the price of
  /// finding them: unrelated words that hold the same letters.
  @Test func findsLettersAnywhereInAWord() throws {
    #expect(
      try found("שלום", in: "השלום ושלום, תשלום")
        == [[0: "שלום"], [0: "שלום"], [0: "שלום"]])
  }

  /// Guard a word that goes on after its last letter was typed, or is typed on
  /// after where it ends.
  @Test func treatsAFinalLetterAsItsOrdinaryForm() throws {
    #expect(try found("כסף", in: "כספים") == [[0: "כספ"]])
    #expect(try found("כספ", in: "אין כסף") == [[0: "כסף"]])
    #expect(try found("ךםןףץ", in: "כמנפצ") == [[0: "כמנפצ"]])
  }

  /// Guard a name typed in lower case, also with an accented letter in it.
  @Test func ignoresCase() throws {
    #expect(try found("iphone", in: "ה-iPhone שלי") == [[0: "iPhone"]])
    #expect(try found("ÉCOLE", in: "école") == [[0: "école"]])
  }

  // MARK: Points and punctuation

  /// Guard that nobody needs to guess what the model wrote between the words,
  /// and that it is highlighted along with them.
  @Test func findsAPhraseWhateverPunctuationIsInIt() throws {
    #expect(try found("מה שלומך", in: "אז מה, שלומך? טוב") == [[0: "מה, שלומך"]])
    #expect(try found("מה, שלומך?", in: "מה שלומך") == [[0: "מה שלומך"]])
    #expect(try found("כן לא", in: "כן , לא") == [[0: "כן , לא"]])
  }

  /// Guard an abbreviation typed without its mark, or with another one.
  @Test(arguments: ["צהל", "צה״ל", "צה\"ל"])
  func findsEverySpellingOfAnAbbreviation(typed: String) throws {
    #expect(
      try found(typed, in: "צהל, צה״ל וצה\"ל") == [[0: "צהל"], [0: "צה״ל"], [0: "צה\"ל"]])
  }

  /// Guard vowel points on either side, also those that are one character with
  /// their letter.
  @Test func ignoresVowelPoints() throws {
    #expect(try found("שלום", in: "אמר שָׁלוֹם לכולם") == [[0: "שָׁלוֹם"]])
    #expect(try found("שָׁלוֹם", in: "שלום") == [[0: "שלום"]])
    #expect(try found("שלום", in: "\u{FB2A}לום") == [[0: "\u{FB2A}לום"]])
  }

  /// Guard two words written as one with a line between them.
  @Test(arguments: ["תל אביב", "תל-אביב", "תל־אביב", "  תל   אביב "])
  func treatsAHyphenAsASpace(typed: String) throws {
    #expect(
      try found(typed, in: "תל אביב, תל-אביב, תל־אביב")
        == [[0: "תל אביב"], [0: "תל-אביב"], [0: "תל־אביב"]])
  }

  // MARK: Phrases

  /// Guard that several words are one place and not several.
  @Test func findsSeveralWordsOnlyInTheOrderTyped() throws {
    #expect(try found("בוקר טוב", in: "טוב בוקר, בוקר מאוד טוב").isEmpty)
    #expect(try found("בוקר טוב", in: "טוב, בוקר טוב") == [[0: "בוקר טוב"]])
  }

  /// Guard a sentence that pauses have split, down to a word with a Segment of
  /// its own.
  @Test func findsAPhraseAcrossSegments() throws {
    #expect(
      try found("מה שלומך היום", in: "שלום, מה", "שלומך היום?")
        == [[0: "מה", 1: "שלומך היום"]])
    #expect(
      try found("מה שלומך היום", in: "שלום, מה…", "שלומך", "היום?")
        == [[0: "מה", 1: "שלומך", 2: "היום"]])
    #expect(try found("שלומך", in: "שלו", "מך").isEmpty)
  }

  // MARK: Counting

  /// Guard the count: letters belong to one Match at most.
  @Test func countsFromTheStartWithoutOverlapping() throws {
    #expect(try found("אא", in: "אאאאא").count == 2)
    #expect(try found("כן כן", in: "כן כן", "כן כן").count == 2)
  }

  /// Guard the arrows, which go from one Match to the one spoken after it.
  @Test func listsMatchesInTheOrderSpoken() throws {
    #expect(
      try found("כן", in: "כן", "לא", "כן וכן") == [[0: "כן"], [2: "כן"], [2: "כן"]])
  }

  /// Guard timestamps, which are not spoken: “3” is not found in the line that
  /// starts at 0:03.
  @Test func findsNumbersOnlyWhereTheyWereSaid() throws {
    #expect(try found("3", in: "אחת", "שתיים", "שלוש", "ארבע", "קומה 3") == [[4: "3"]])
  }

  /// Guard characters made of several, which a highlight may not split.
  @Test func coversWholeCharacters() throws {
    #expect(try found("👩", in: "👩‍👩‍👧 כאן") == [[0: "👩‍👩‍👧"]])
  }

  // MARK: Nothing to search for or in

  /// Guard against finding every place there is once only a comma is typed.
  @Test(arguments: ["", "  ", "?!", " - ", "\u{05B8}"])
  func searchesForNothingWhenNoLettersAreLeft(typed: String) {
    #expect(SearchWords(typed) == nil)
  }

  /// Guard a Recording with no speech in it, or less than what was typed.
  @Test func findsNothingWhereNothingWasSaid() throws {
    #expect(try found("שלום").isEmpty)
    #expect(try found("שלום", in: "ש").isEmpty)
  }

  // MARK: Names

  /// Guard that a name follows the same rules as a Transcript.
  @Test func findsWordsInAName() throws {
    let name = "פגישה בתל-אביב עם Dana"

    let places = try #require(SearchWords("תל אביב")).ranges(in: name)
    #expect(places.map { name[$0] } == ["תל-אביב"])
    let person = try #require(SearchWords("dana")).ranges(in: name)
    #expect(person.map { name[$0] } == ["Dana"])
    #expect(try #require(SearchWords("יוסי")).ranges(in: name).isEmpty)
  }
}
