import Testing

import TamlilCore

/// Specify how the speech a recognizer heard between two pauses becomes a
/// Segment.
@Suite struct SegmentTests {
  /// Guard that times count from the start of the Recording, although the
  /// recognizer restarts its token times at zero after every pause.
  @Test func spansFromTheFirstTokenToTheLastMeasuredFromTheStartOfTheRecording() throws {
    let segment = try #require(
      Segment(text: " מה שלומך?", tokenTimes: [0.5, 0.75, 1.25, 2], offset: 20))

    #expect(segment == Segment(start: 20.5, end: 22, text: "מה שלומך?"))
  }

  /// Guard against empty lines in a Transcript: a pause that follows only
  /// silence ends no Segment.
  @Test func isAbsentWhenNothingWasSaid() {
    #expect(Segment(text: " ", tokenTimes: [], offset: 20) == nil)
  }
}
