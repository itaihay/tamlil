import Foundation
import Testing

import TamlilCore

/// Specify which Segment of a Transcript is heard at a time of its Recording.
@Suite struct HeardSegmentTests {
  /// Speech from 2 to 5 seconds, from 5 to 8, and after a pause from 12 to 15.
  private let segments = [(2.0, 5.0), (5, 8), (12, 15)].map {
    Segment(start: $0.0, end: $0.1, text: "שלום")
  }

  @Test func isTheOneBeingSpoken() {
    #expect(segments.index(heardAt: 3) == 0)
    #expect(segments.index(heardAt: 6.5) == 1)
    #expect(segments.index(heardAt: 14) == 2)
  }

  /// Guard a move to a Segment's start, which must highlight that very one.
  @Test func isTheOneThatStartsAtThatTime() {
    #expect(segments.index(heardAt: 2) == 0)
    #expect(segments.index(heardAt: 5) == 1)
    #expect(segments.index(heardAt: 12) == 2)
  }

  /// Guard a time that the audio rounds down after such a move.
  @Test func isTheOneThatStartsAHairLater() {
    #expect(segments.index(heardAt: 1.99) == 0)
    #expect(segments.index(heardAt: 4.9999) == 1)
    #expect(segments.index(heardAt: 11.99) == 2)
    // But no sooner than that.
    #expect(segments.index(heardAt: 4.9) == 0)
  }

  @Test func isTheOneBeforeInAPause() {
    #expect(segments.index(heardAt: 8) == 1)
    #expect(segments.index(heardAt: 11.9) == 1)
  }

  @Test func isNoneBeforeTheFirst() {
    #expect(segments.index(heardAt: 0) == nil)
    #expect(segments.index(heardAt: 1.9) == nil)
  }

  @Test func isTheFirstAtTheVeryBeginningIfItStartsThere() {
    #expect([Segment(start: 0, end: 1, text: "שלום")].index(heardAt: 0) == 0)
  }

  /// Guard the silence after the last words, and the end of the Recording itself.
  @Test func isTheLastFromItsStartOn() {
    #expect(segments.index(heardAt: 15) == 2)
    #expect(segments.index(heardAt: 3600) == 2)
  }

  /// Guard people who talk over each other, once a line is one Speaker's.
  @Test func isTheLaterOfTwoThatOverlap() {
    let segments = [(0.0, 10.0), (4, 6), (12, 14)].map {
      Segment(start: $0.0, end: $0.1, text: "שלום")
    }

    #expect(segments.index(heardAt: 3) == 0)
    #expect(segments.index(heardAt: 5) == 1)
    #expect(segments.index(heardAt: 8) == 1)
  }

  @Test func isNoneInATranscriptWithoutSpeech() {
    #expect(Transcript(segments: []).segments.index(heardAt: 0) == nil)
    #expect(Transcript(segments: []).segments.index(heardAt: 7) == nil)
  }

  /// Guard every line of a long Transcript, whose starts are not round numbers.
  @Test func findsEachOfManyByItsStart() {
    let segments = (0..<4000).map {
      Segment(start: Double($0) * 3.04 + 0.32, end: Double($0) * 3.04 + 2, text: "שלום")
    }

    for (index, segment) in segments.enumerated() {
      #expect(segments.index(heardAt: segment.start) == index)
      #expect(segments.index(heardAt: segment.end) == index)
    }
  }
}
