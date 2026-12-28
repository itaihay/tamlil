import Foundation
import Testing

@testable import TamlilCore

/// Specify where a Segment is divided into the lines of several Speakers.
///
/// The turns are scripted, because it is the dividing that is tested here and not the models.
@Suite struct SplitLineTests {
  /// One Segment of 12 seconds, whose words come a second apart from 0.5 on.
  private let segment = SplitLineTests.segment(
    "אחת שתיים שלוש ארבע חמש שש שבע שמונה תשע עשר", from: 0.5)

  /// Return a Segment of the words in `text`, each a second after the one before.
  private static func segment(_ text: String, from start: TimeInterval) -> Segment {
    let words = text.split(separator: " ").enumerated().map { index, word in
      Word(start: start + Double(index), text: (index == 0 ? "" : " ") + word)
    }
    return Segment(start: start, end: words.last?.start ?? start, text: text, words: words)
  }

  private func lines(
    of segments: Segment..., heard turns: (start: Double, end: Double, voice: Int)...
  ) -> [SpokenLine] {
    let models = SpeakerModels(
      segmentation: ModelID(repository: "owner/turns", commit: "1", variant: "int8"),
      embedding: ModelID(repository: "owner/voices", commit: "1", variant: "resnet"))
    let turns = turns.map { SpeakerTurn(start: $0.start, end: $0.end, voice: $0.voice) }
    return Transcript(segments: segments)
      .lines(labelledBy: Labelling(models: models, turns: turns))
  }

  /// Write each line as its Speaker's number and what they say.
  private func written(_ lines: [SpokenLine]) -> [String] {
    lines.map { "\($0.speaker?.number ?? 0): \($0.text)" }
  }

  // MARK: One Speaker after another

  /// Guard a question and its answer with no pause between them. The last word of the first
  /// Speaker is timed after they stopped, and the first of the second long after they began.
  @Test func splitsWhereAnotherSpeakerStarts() {
    let segment = Segment(
      start: 0.4, end: 3, text: "כמה זמן נוסעים? בערך שעה.",
      words: [
        Word(start: 0.4, text: "כמה"), Word(start: 0.8, text: " זמן"),
        Word(start: 1.55, text: " נוסעים?"), Word(start: 2.4, text: " בערך"),
        Word(start: 3, text: " שעה."),
      ])
    let lines = lines(of: segment, heard: (0, 1.5, 0), (1.6, 3.1, 1))
    #expect(written(lines) == ["1: כמה זמן נוסעים?", "2: בערך שעה."])
    // The second is timed by its Speaker, for playing from it to miss nothing.
    #expect(lines.map(\.start) == [0.4, 1.6])
  }

  /// Guard a word that comes at the very moment another starts, which is theirs.
  @Test func givesAWordAtTheStartOfASpeakerToThem() {
    let lines = lines(of: segment, heard: (0, 4.5, 0), (4.5, 12, 1))
    #expect(written(lines) == ["1: אחת שתיים שלוש ארבע", "2: חמש שש שבע שמונה תשע עשר"])
    #expect(lines.map(\.start) == [0.5, 4.5])
  }

  @Test func splitsAtEachOfSeveralChanges() {
    let lines = lines(
      of: segment, heard: (0, 2, 4), (2, 3.2, 1), (3.2, 7, 4), (7.1, 8.1, 0), (8.2, 12, 1))
    #expect(
      written(lines) == [
        "1: אחת שתיים", "2: שלוש", "1: ארבע חמש שש שבע", "3: שמונה", "2: תשע עשר",
      ])
    #expect(lines.map(\.start) == [0.5, 2, 3.2, 7.1, 8.2])
  }

  /// Guard one whom the models hear pause: only another Speaker begins a line.
  @Test func keepsTogetherWhatOneSpeakerSaysWithPauses() {
    let lines = lines(of: segment, heard: (0, 3, 0), (5, 8, 0), (8.8, 12, 0))
    #expect(written(lines) == ["1: \(segment.text)"])
  }

  // MARK: At the ends of a Segment

  /// Guard an empty line, where a change leaves nothing on one side of it.
  @Test(arguments: [
    // Before the first word, and at it.
    [(-3.0, 0.2, 0), (0.2, 12, 1)], [(-3, 0.5, 0), (0.5, 12, 1)],
    // After the last word.
    [(0, 9.8, 1), (9.8, 14, 0)],
  ])
  func leavesASegmentWholeWhenTheChangeIsAtItsEnd(
    turns: [(start: Double, end: Double, voice: Int)]
  ) {
    let models = FakeSpeakers().models
    let labelling = Labelling(
      models: models, turns: turns.map { SpeakerTurn(start: $0.start, end: $0.end, voice: $0.voice) })
    let lines = Transcript(segments: [segment]).lines(labelledBy: labelling)
    #expect(lines.map(\.text) == [segment.text])
    #expect(lines.map(\.start) == [segment.start])
    #expect(lines.map { $0.speaker?.voice } == [1])
  }

  @Test func splitsOffAFirstAndALastWord() {
    let lines = lines(of: segment, heard: (0, 1, 0), (1, 9, 1), (9, 10, 0))
    #expect(written(lines) == ["1: אחת", "2: שתיים שלוש ארבע חמש שש שבע שמונה תשע", "1: עשר"])
  }

  /// Guard a change that falls in the pause between two Segments.
  @Test func labelsTheNextSegmentAfterAChangeBetweenTheTwo() {
    let next = Self.segment("כן בטח", from: 13.5)
    let lines = lines(of: segment, next, heard: (0, 11, 0), (13, 15, 1))
    #expect(written(lines) == ["1: \(segment.text)", "2: כן בטח"])
    #expect(lines.map(\.start) == [0.5, 13.5])
  }

  // MARK: Several at once

  /// Guard "כן, כן" over somebody who goes on, for whose words these are taken.
  @Test func staysWithASpeakerWhoIsTalkedOver() {
    let lines = lines(of: segment, heard: (0, 12, 0), (4, 5.5, 1))
    #expect(written(lines) == ["1: \(segment.text)"])
  }

  /// Guard one who takes a breath while the other says it, so that the models hear two turns.
  @Test func staysWithASpeakerWhoPausesWhileTalkedOver() {
    let lines = lines(of: segment, heard: (0, 4.6, 0), (4, 5.5, 1), (5, 12, 0))
    #expect(written(lines) == ["1: \(segment.text)"])
  }

  /// Guard cross talk: it stays with whoever was talking, and the other has a line from where
  /// they carry on alone.
  @Test func changesOnlyOnceTheOtherCarriesOnAlone() {
    let lines = lines(of: segment, heard: (0, 6, 0), (3, 12, 1))
    #expect(written(lines) == ["1: אחת שתיים שלוש ארבע חמש שש", "2: שבע שמונה תשע עשר"])
    #expect(lines.map(\.start) == [0.5, 6])
  }

  /// Guard the last word of one who was talked over at the end, which is timed late.
  @Test func leavesALateLastWordWithItsSpeaker() {
    let lines = lines(of: segment, heard: (0, 5.4, 0), (5.1, 12, 1))
    #expect(written(lines) == ["1: אחת שתיים שלוש ארבע חמש שש", "2: שבע שמונה תשע עשר"])
    // Not before the word that is in the line above.
    #expect(lines.map(\.start) == [0.5, 5.5])
  }

  /// Guard two who begin together after another: neither is alone, but the third has stopped.
  @Test func givesCrossTalkOfTwoOthersToOneOfThem() {
    let lines = lines(of: segment, heard: (0, 4, 0), (4.1, 9, 2), (4.1, 8, 1))
    #expect(lines.map { $0.speaker?.voice } == [0, 1, 2])
    #expect(lines.map(\.text) == ["אחת שתיים שלוש ארבע", "חמש שש שבע שמונה", "תשע עשר"])
  }

  // MARK: How short a change can be

  /// Guard an answer of one word, and the text against scraps of a voice that nobody has.
  @Test func givesALineOnlyToAChangeThatIsLongEnough() {
    let least = Conversation.shortestChange
    #expect(
      written(lines(of: segment, heard: (0, 4, 0), (4, 4 + least, 1), (4.75, 12, 0)))
        == ["1: אחת שתיים שלוש ארבע", "2: חמש", "1: שש שבע שמונה תשע עשר"])
    #expect(
      written(lines(of: segment, heard: (0, 4, 0), (4, 3.9 + least, 1), (4.75, 12, 0)))
        == ["1: \(segment.text)"])
  }

  /// Guard an answer between two pauses, which is a Segment of its own however short it is.
  @Test func labelsAShortSegmentByWhoIsHeardInIt() {
    let answer = Segment(
      start: 14, end: 14.2, text: "כן.", words: [Word(start: 14, text: "כן.")])
    let next = Self.segment("ואז הלכנו", from: 16)
    let lines = lines(of: segment, answer, next, heard: (0, 12, 0), (13.8, 14.2, 1), (15.8, 18, 0))
    #expect(written(lines) == ["1: \(segment.text)", "2: כן.", "1: ואז הלכנו"])
  }

  // MARK: Numbers

  /// Guard the order a reader sees, which goes by the lines and not the Segments: the second
  /// has most of the Segment.
  @Test func numbersSpeakersByTheirFirstLineAfterSplitting() {
    let lines = lines(of: segment, heard: (0, 2, 1), (2, 12, 0))
    #expect(lines.map(\.speaker) == [Speaker(voice: 1, number: 1), Speaker(voice: 0, number: 2)])
  }

  // MARK: The words

  /// Guard every word, wherever changes fall and however many talk at once.
  @Test func losesAndRepeatsNoWord() {
    let segments = [
      segment, Self.segment("ועוד — משהו, אחד־שניים 12:30 ארה\"ב", from: 11.7),
      Self.segment("סוף", from: 20),
    ]
    let models = FakeSpeakers().models
    var numbers = SystemRandomNumberGenerator()
    for _ in 0..<500 {
      let turns = (0..<Int.random(in: 1...14, using: &numbers)).map { _ in
        let start = Double.random(in: -1...20, using: &numbers)
        return SpeakerTurn(
          start: start, end: start + .random(in: 0.3...6, using: &numbers),
          voice: .random(in: 0...3, using: &numbers))
      }
      let lines = Transcript(segments: segments)
        .lines(labelledBy: Labelling(models: models, turns: turns))
      #expect(
        lines.map(\.text).joined(separator: " ") == segments.map(\.text).joined(separator: " "),
        "\(turns)")
      #expect(lines.allSatisfy { !$0.text.isEmpty && $0.speaker != nil }, "\(turns)")
      #expect(lines.map(\.start) == lines.map(\.start).sorted(), "\(turns)")
      // Each Segment still begins a line.
      #expect(Set(segments.map(\.start)).isSubset(of: lines.map(\.start)), "\(turns)")
    }
  }

  /// Guard a Transcript that was saved before Tamlil kept the times of words, and a file whose
  /// words are not those of its text.
  @Test(arguments: [nil, [], [Word(start: 0.5, text: "אחת"), Word(start: 5, text: " אחרת")]])
  func leavesASegmentWholeWithoutTheTimesOfItsWords(words: [Word]?) {
    let segment = Segment(start: 0.5, end: 9.5, text: "אחת שתיים", words: words)
    let lines = lines(of: segment, heard: (0, 3, 0), (3, 10, 1))
    #expect(written(lines) == ["1: אחת שתיים"])
    #expect(lines[0].speaker?.voice == 1)
  }

  /// Guard hiding, and everyone who does not detect Speakers.
  @Test func leavesEverySegmentWholeWithoutALabelling() {
    #expect(
      Transcript(segments: [segment]).lines()
        == [SpokenLine(start: segment.start, text: segment.text)])
  }

  // MARK: A page whose lines change

  /// Guard the line that is marked while its Recording plays.
  @Test func findsTheLineThatIsHeardAmongTheSplitOnes() {
    let split = lines(of: segment, heard: (0, 4, 0), (4, 12, 1))
    #expect(split.index(heardAt: 3.9) == 0)
    #expect(split.index(heardAt: 4) == 1)
    #expect(Transcript(segments: [segment]).lines().index(heardAt: 4) == 0)
  }

  /// Guard the place of a reader when labels appear, are hidden, or are shown.
  @Test func findsThePlaceOfALineAmongOthers() {
    let next = Self.segment("כן בטח", from: 13.5)
    let whole = Transcript(segments: [segment, next]).lines()
    let split = lines(of: segment, next, heard: (0, 4, 0), (4, 11, 1), (13, 15, 0))
    #expect(split.count == 3)
    #expect(whole.map { split.index(showing: $0) } == [0, 2])
    #expect(split.map { whole.index(showing: $0) } == [0, 0, 1])
    #expect([SpokenLine]().index(showing: whole[0]) == nil)
  }
}
