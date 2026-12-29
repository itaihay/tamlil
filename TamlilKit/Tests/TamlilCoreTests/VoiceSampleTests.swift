import Foundation
import TamlilCore
import Testing

/// Specify which parts of a Recording are played for the person to hear a Speaker.
@Suite struct VoiceSampleTests {
  /// Return a Segment of these words, one after another, from the time each is recognized.
  private func segment(_ words: [(TimeInterval, String)]) -> Segment {
    let words = words.enumerated().map { index, word in
      Word(start: word.0, text: (index == 0 ? "" : " ") + word.1)
    }
    return Segment(
      start: words[0].start, end: words[words.count - 1].start, text: words.map(\.text).joined(),
      words: words)
  }

  /// Return the words of `text` as recognized 0.5 s apart, the first of them 0.4 s after it is
  /// begun at `start`, as they typically are.
  private func said(_ text: String, from start: TimeInterval) -> Segment {
    segment(
      text.split(separator: " ").enumerated().map {
        (start + 0.4 + 0.5 * Double($0.offset), String($0.element))
      })
  }

  /// Return as many words, each of them told by its number.
  private func words(_ count: Int) -> String {
    (1...count).map { "מילה\($0)" }.joined(separator: " ")
  }

  private func labelling(
    _ turns: [(TimeInterval, TimeInterval, Int)], merges: [Labelling.Merge] = []
  ) -> Labelling {
    Labelling(
      models: FakeSpeakers().models,
      turns: turns.map { SpeakerTurn(start: $0.0, end: $0.1, voice: $0.2) }, merges: merges)
  }

  /// Return the Voice Samples of each Speaker by number, checking that the row shows the first.
  private func samples(
    _ segments: [Segment], _ labelling: Labelling
  ) -> [Int: [VoiceSample]] {
    let transcript = Transcript(segments: segments)
    let speakers = transcript.speakers(labelledBy: labelling)
    #expect(
      speakers.map(\.speaker)
        == transcript.lines(labelledBy: labelling).speakers.map(\.speaker))
    for listed in speakers {
      #expect((1...3).contains(listed.voiceSamples.count))
      #expect(listed.sample == listed.voiceSamples.first?.text)
      for sample in listed.voiceSamples { #expect(sample.start >= 0 && sample.end > sample.start) }
    }
    return Dictionary(uniqueKeysWithValues: speakers.map { ($0.speaker.number, $0.voiceSamples) })
  }

  // MARK: Where one begins and ends

  /// Guard the late times of words: the first began before it was recognized, and the last is not
  /// over by then.
  @Test func playsALineFromTheStartOfTheTurnToItsEnd() {
    let found = samples([said(words(8), from: 10)], labelling([(10, 14.6, 0)]))
    #expect(found == [1: [VoiceSample(start: 9.85, end: 14.75, text: words(8))]])
  }

  /// Guard somebody who begins right after another: neither is heard with the other.
  @Test func leavesOutWhoTalksRightBeforeAndAfter() {
    let found = samples(
      [said(words(8), from: 0), said("ואז אני", from: 4), said(words(8), from: 5.2)],
      labelling([(0, 4, 0), (4, 5.2, 1), (5.2, 9.2, 0)]))
    #expect(found[2] == [VoiceSample(start: 4, end: 5.2, text: "ואז אני")])
    #expect(found[1]?.map(\.start).sorted() == [0, 5.2])
    #expect(found[1]?.map(\.end).sorted() == [4, 9.35])
  }

  /// Guard a turn that goes on through a cough, or through words that were not recognized.
  @Test func playsNoMoreThanTheWordsOfALongerTurn() throws {
    let found = samples([said(words(8), from: 10)], labelling([(2, 30, 0)]))
    let sample = try #require(found[1]?.first)
    // Any word begins within about a second of being recognized, and none goes on for as long.
    #expect(sample.start < 10 && sample.start > 9)
    #expect(sample.end > 13.9 + 0.4 && sample.end < 15)
  }

  /// Guard words that the speaker models took for no speech.
  @Test func playsALineInWhichNobodyWasHeard() throws {
    let found = samples(
      [said(words(8), from: 0), said("כן", from: 20)], labelling([(0, 4.4, 0)]))
    let sample = try #require(found[1]?.last)
    #expect(sample.text == "כן" && sample.start < 20.1 && sample.end > 20.7)
  }

  @Test func playsAWholeLineWhoseWordsHaveNoTimes() {
    let found = samples([Segment(start: 5, end: 9, text: "שלום לכם")], labelling([(4.8, 9.3, 0)]))
    #expect(found[1]?.map(\.text) == ["שלום לכם"])
    #expect(found[1].map { $0[0].start <= 4.8 && $0[0].end >= 9.3 } == true)
  }

  // MARK: Long lines

  /// Guard the end of a longer line: it is cut where there is silence, and the text goes no
  /// further than the sound.
  @Test func cutsALongLineInAPause() throws {
    let line = segment(
      (0..<12).map { (0.4 + 0.5 * Double($0), $0 == 11 ? "סוף." : "א\($0)") }
        + (0..<20).map { (7 + 0.5 * Double($0), "ב\($0)") })
    let found = samples([line], labelling([(0, 17, 0)]))
    let sample = try #require(found[1]?.first)
    #expect(sample.text.hasPrefix("א0 ") && sample.text.hasSuffix(" סוף."))
    // Between the two words, which are recognized at 5.9 and 7.
    #expect(sample.start == 0 && sample.end > 6.2 && sample.end < 6.7)
  }

  /// Guard a pause in which the turn ends, for want of a full stop.
  @Test func cutsALongLineBetweenTwoTurns() throws {
    let line = segment(
      (0..<12).map { (0.4 + 0.5 * Double($0), "א\($0)") }
        + (0..<14).map { (7.4 + 0.5 * Double($0), "ב\($0)") })
    let found = samples([line], labelling([(0, 6.2, 0), (7, 14.3, 0)]))
    let sample = try #require(found[1]?.first)
    #expect(found[1]?.count == 1)
    #expect(abs(sample.start - 6.85) < 0.001 && abs(sample.end - 14.45) < 0.001)
    #expect(sample.text.hasPrefix("ב0 ") && sample.text.hasSuffix(" ב13"))
  }

  /// Guard one who talks on and on without a pause: whole words all the same, and not for longer.
  @Test func cutsALongLineBetweenWordsWithoutAPause() throws {
    let found = samples([said(words(60), from: 0)], labelling([(0, 30.05, 0)]))
    let sample = try #require(found[1]?.first)
    #expect(sample.end - sample.start <= 10 && sample.end - sample.start > 9)
    let all = words(60).split(separator: " ")
    let heard = sample.text.split(separator: " ")
    let first = try #require(all.firstIndex(of: heard[0]))
    #expect(Array(all[first...].prefix(heard.count)) == heard)
    // It is the words of that time.
    #expect(abs(sample.start - 0.5 * Double(first)) < 0.3)
    #expect(abs(sample.end - 0.5 * Double(first + heard.count)) < 0.3)
  }

  // MARK: Which lines

  /// Guard the order: the longest first, then others from elsewhere in the Recording.
  @Test func choosesLongLinesFromDifferentParts() {
    let found = samples(
      [
        said(words(10), from: 0), said(words(16), from: 10), said(words(15), from: 20),
        said(words(8), from: 100), said("כן", from: 150), said(words(9), from: 200),
      ],
      labelling([
        (0, 5.3, 0), (10, 18.3, 0), (20, 27.8, 0), (100, 104.3, 0), (150, 150.7, 0),
        (200, 204.8, 0),
      ]))
    #expect(found[1]?.map(\.start) == [9.85, 199.85, 99.85])
  }

  /// Guard one who only ever says a word or two.
  @Test func givesABriefSpeakerTheLongestTheyHave() {
    let found = samples(
      [said(words(12), from: 0), said("כן", from: 7), said("לא עכשיו", from: 9)],
      labelling([(0, 6.3, 0), (7, 7.7, 1), (9, 10.2, 1)]))
    #expect(found[2]?.map(\.text) == ["לא עכשיו", "כן"])
  }

  /// Guard cross talk: a shorter line in which one is alone comes before a longer one that others
  /// talk over.
  @Test func prefersLinesInWhichNobodyElseTalks() {
    let found = samples(
      [said(words(18), from: 0), said(words(8), from: 20), said(words(8), from: 30)],
      labelling([(0, 9.3, 0), (4, 5.5, 1), (20, 24.3, 0), (30, 34.3, 1)]))
    #expect(found[1]?.map(\.start) == [20 - 0.15, 0])
    #expect(found[2]?.map(\.start) == [30 - 0.15])
  }

  /// Guard the part of a line without the cross talk in it, if that is long enough.
  @Test func leavesTheCrossTalkOutOfALine() throws {
    let line = segment(
      (0..<8).map { (0.4 + 0.5 * Double($0), $0 == 7 ? "סוף." : "א\($0)") }
        + (0..<8).map { (5.4 + 0.5 * Double($0), "ב\($0)") })
    let found = samples([line], labelling([(0, 9.5, 0), (6, 7, 1)]))
    let sample = try #require(found[1]?.first)
    #expect(sample.text.hasSuffix(" סוף.") && sample.end < 5.1)
  }

  /// Guard one who has a line only in cross talk: they can still be heard.
  @Test func givesOneWhoIsNeverAloneAVoiceSample() {
    let found = samples(
      [said(words(8), from: 0), said(words(4), from: 4.6)],
      labelling([(0, 4.5, 0), (4.6, 6.8, 1), (4.7, 6.7, 2)]))
    #expect(found[2]?.map(\.text) == [words(4)])
  }

  // MARK: Merges

  /// Guard both ways: a merged Speaker has the lines of all, and each has only their own again.
  @Test func takesThoseOfAMergedSpeakerFromAllTheirLines() throws {
    let segments = [
      said(words(6), from: 0), said(words(8), from: 10), said(words(14), from: 20),
      said(words(10), from: 30),
    ]
    let detected = labelling([(0, 3.3, 0), (10, 14.3, 1), (20, 27.3, 2), (30, 35.3, 0)])
    var merged = detected
    let speakers = Transcript(segments: segments).speakers(labelledBy: detected).map(\.speaker)
    merged.merge(speakers[0], with: speakers[2])

    let found = samples(segments, merged)
    #expect(found.keys.sorted() == [1, 2])
    #expect(found[1]?.map(\.start) == [19.85, 29.85, 0])
    #expect(found[2]?.map(\.start) == [9.85])

    merged.separate(speakers[2].voice)
    #expect(samples(segments, merged) == samples(segments, detected))
    #expect(samples(segments, detected)[1]?.map(\.start) == [29.85, 0])
    #expect(samples(segments, detected)[3]?.map(\.start) == [19.85])
  }

  /// Guard two voices of one person that are heard at once, which is nobody else talking.
  @Test func takesTheVoicesOfAMergedSpeakerForOne() {
    let segments = [said(words(16), from: 0)]
    let turns = [(0.0, 8.4, 0), (3.0, 4.0, 1)]
    let merge = Labelling.Merge(voices: [0, 1])
    let found = samples(segments, labelling(turns, merges: [merge]))
    #expect(found[1] == [VoiceSample(start: 0, end: 8.55, text: words(16))])
  }
}
