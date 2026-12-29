import Foundation
import Testing

@testable import TamlilCore

/// Specify which voices of different Stretches are taken for one Speaker.
@Suite struct VoiceMatchingTests {
  /// Two distances around the one that decides, close to it.
  private let within = VoiceMatching.threshold - 0.01
  private let beyond = VoiceMatching.threshold + 0.01

  /// Return a voice of the person `person`, all of whom are as far apart as those who are nothing
  /// alike.
  ///
  /// It is `distance` away from how they usually sound, in the direction of `other` if that is
  /// given and of nobody otherwise.
  private func voice(
    _ person: Int, in stretch: Int, away distance: Float = 0, toward other: Int? = nil,
    speech: TimeInterval = 20
  ) -> HeardVoice {
    var embedding = [Float](repeating: 0, count: 40)
    embedding[person] = 1 - distance
    embedding[other ?? 39] = (1 - embedding[person] * embedding[person]).squareRoot()
    return HeardVoice(stretch: stretch, embedding: embedding, speech: speech)
  }

  private func speakers(_ voices: [HeardVoice]) -> [Int] { VoiceMatching.speakers(of: voices) }

  @Test func matchesNothingWhenNobodyWasHeard() {
    #expect(speakers([]) == [])
  }

  /// Guard one who speaks at the start and at the end, however long nobody hears them.
  @Test func knowsAPersonOfTheFirstStretchAgainInTheLast() {
    let voices =
      [voice(0, in: 0), voice(1, in: 0)] + (1..<40).map { voice(1, in: $0) }
      + [voice(1, in: 40), voice(0, in: 40, away: 0.2)]
    #expect(speakers(voices) == [0, 1] + (1..<40).map { _ in 1 } + [1, 0])
  }

  @Test func keepsTrackOfPeopleWhoAreMissingFromSomeStretches() {
    let voices = [
      voice(0, in: 0), voice(1, in: 0),
      voice(2, in: 1, away: 0.1), voice(0, in: 1, away: 0.1),
      voice(1, in: 2, away: 0.1),
      voice(2, in: 3), voice(1, in: 3, away: 0.2), voice(0, in: 3),
    ]
    #expect(speakers(voices) == [0, 1, 2, 0, 1, 2, 1, 0])
  }

  /// Guard one who says a word: they are somebody of their own, unless they are known.
  @Test func matchesOneWhoIsHeardOnlyBriefly() {
    let voices = [
      voice(0, in: 0), voice(1, in: 0),
      voice(0, in: 1), voice(2, in: 1, speech: 0.5),
      voice(1, in: 2, away: 0.2, speech: 0.5), voice(0, in: 2),
    ]
    #expect(speakers(voices) == [0, 1, 0, 2, 1, 0])
  }

  // MARK: In doubt

  /// Guard two people who sound alike, where only a Merge could fix one mistake and nothing the
  /// other.
  @Test func keepsTwoSimilarVoicesApartWhenInDoubt() {
    #expect(speakers([voice(0, in: 0), voice(0, in: 1, away: beyond)]) == [0, 1])
    #expect(speakers([voice(0, in: 0), voice(0, in: 1, away: within)]) == [0, 0])
  }

  /// Guard two people against a voice in the middle that is like both.
  @Test func doesNotJoinTwoPeopleThroughAVoiceBetweenThem() {
    let voices = [
      voice(0, in: 0), voice(1, in: 1), voice(0, in: 2, away: 0.25, toward: 1),
    ]
    #expect(speakers(voices) == [0, 1, 0])
  }

  /// Guard what the engine heard apart, even where it sounds the same.
  @Test func neverJoinsTwoVoicesOfOneStretch() {
    let voices = [
      voice(0, in: 0), voice(0, in: 0), voice(0, in: 1, away: 0.1), voice(0, in: 2),
    ]
    let found = speakers(voices)
    #expect(found[0] != found[1])
    #expect(Set(found).count == 2)
  }

  /// Guard the best match against the first that will do.
  @Test func takesTheClosestOfSeveral() {
    let voices = [
      voice(0, in: 0, away: 0.2, toward: 1), voice(0, in: 0), voice(0, in: 1),
      voice(0, in: 1, away: 0.2, toward: 1),
    ]
    #expect(speakers(voices) == [0, 1, 1, 0])
  }

  // MARK: More than ten

  /// Guard the limit, and those who talk the most: they stay ten different people, and only those
  /// who say the least are taken for the one they are most like.
  @Test func reportsAtMostTenSpeakers() {
    var voices = (0..<10).map { voice($0, in: $0 / 5, speech: 30) }
    voices.append(voice(10, in: 2, away: 0.1, toward: 3, speech: 2))
    voices.append(voice(11, in: 2, away: 0.1, toward: 7, speech: 1))
    voices += (0..<10).map { voice($0, in: 3, speech: 30) }
    let ten = Array(0..<10)
    #expect(speakers(voices) == ten + [3, 7] + ten)
  }

  /// Guard the ten who talk the most against being joined, however alike two of them are.
  @Test func keepsTheTenWhoTalkTheMostApart() {
    let voices =
      [voice(0, in: 0, speech: 1)] + (1..<10).map { voice($0, in: $0, speech: 30) }
      + [voice(1, in: 11, away: beyond, speech: 30)]
    let found = speakers(voices)
    #expect(Set(found).count == 10)
    #expect(Set(found[1...]).count == 10)
  }

  /// Guard one who is too many against being taken for somebody they were heard beside.
  @Test func takesOneTooManyForSomebodyOfAnotherStretch() {
    let voices =
      (0..<10).map { voice($0, in: $0 == 9 ? 1 : 0, speech: 30) }
      + [voice(10, in: 0, away: 0.1, toward: 3, speech: 1)]
    #expect(speakers(voices).last == 9)
  }

  /// Guard one who says little against losing their place to what is left over of one who talks the
  /// most, whose voice was unlike itself in some Stretches.
  @Test func joinsWhatSoundsAlikeAsAWholeBeforeAnyoneLosesTheirPlace() {
    let first =
      [voice(0, in: 0, away: 0.2, toward: 20), voice(0, in: 1, away: 0.2, toward: 21)]
      + (2..<6).map { voice(0, in: $0, away: 0.3, toward: 21 + $0 / 2) }
    let others = (1..<10).map { voice($0, in: 5 + $0, speech: 2) }
    // In doubt they stay apart as long as there are places for all.
    #expect(speakers(first) == [0, 0, 1, 1, 2, 2])
    #expect(speakers(first + others) == [0, 0, 0, 0, 0, 0] + Array(1..<10))
  }

  @Test func reportsAtMostTenOfOneStretch() {
    let voices = (0..<13).map { voice($0, in: 0, speech: TimeInterval(30 - $0)) }
    let found = speakers(voices)
    #expect(Array(found.prefix(10)) == Array(0..<10))
    #expect(Set(found).count == 10)
  }

  // MARK: Fewer, because the person says so

  private func speakers(_ voices: [HeardVoice], atMost count: Int) -> [Int] {
    VoiceMatching.speakers(of: voices, atMost: count)
  }

  /// Guard the people themselves: what is joined are the halves of one, and nobody else, although
  /// Automatic is in doubt.
  @Test func joinsTheHalvesOfOnePersonFirst() {
    let voices = [
      voice(0, in: 0), voice(1, in: 0), voice(2, in: 1), voice(0, in: 1, away: 0.5, toward: 10),
      voice(1, in: 2, away: 0.55, toward: 11), voice(2, in: 2),
    ]
    #expect(speakers(voices) == [0, 1, 2, 3, 4, 2])
    #expect(speakers(voices, atMost: 4) == [0, 1, 2, 0, 3, 2])
    #expect(speakers(voices, atMost: 3) == [0, 1, 2, 0, 1, 2])
  }

  @Test(arguments: [3, 4, 10])
  func splitsNobodyToMakeUpTheNumber(count: Int) {
    let voices = [voice(0, in: 0), voice(1, in: 0), voice(2, in: 1), voice(0, in: 1, away: 0.2)]
    #expect(speakers(voices, atMost: count) == [0, 1, 2, 0])
  }

  /// Guard two who were heard beside each other, who are two people as long as others are left to
  /// join, however alike they sound.
  @Test func joinsVoicesOfOneStretchOnlyWhenNothingElseIsLeft() {
    let voices = [voice(0, in: 0), voice(0, in: 0, away: 0.1), voice(1, in: 1)]
    #expect(speakers(voices, atMost: 2)[0] != speakers(voices, atMost: 2)[1])
    let one = [voice(0, in: 0), voice(1, in: 0), voice(0, in: 0, away: 0.3)]
    #expect(speakers(one) == [0, 1, 2])
    #expect(speakers(one, atMost: 2) == [0, 1, 0])
  }

  /// Guard one who says little beside people who talk a lot: they stay who they are, and the two
  /// halves of one of the others are joined.
  @Test func keepsAQuietPersonAmongPeopleWhoTalkALot() {
    let voices =
      (0..<4).flatMap { [voice(0, in: $0, speech: 50), voice(1, in: $0, speech: 60)] }
      + [voice(2, in: 3, speech: 6)]
      + (4..<8).flatMap { [voice(0, in: $0, away: 0.5, speech: 50), voice(1, in: $0, speech: 60)] }
    #expect(Set(speakers(voices)).count == 4)
    let half = [0, 1, 0, 1, 0, 1, 0, 1]
    #expect(speakers(voices, atMost: 3) == half + [2] + half)
  }

  /// Guard the places of people against what is no person: a moment of a voice that is like nobody.
  @Test func givesNoPlaceToAScrapOfAVoice() {
    let voices = [
      voice(0, in: 0, speech: 60), voice(1, in: 0, speech: 50), voice(3, in: 1, speech: 0.6),
      voice(0, in: 1, speech: 60), voice(2, in: 1, away: 0.1, toward: 1, speech: 50),
    ]
    let found = speakers(voices, atMost: 3)
    #expect(Set([found[0], found[1], found[4]]).count == 3)
    #expect(found[3] == found[0])
  }
}
