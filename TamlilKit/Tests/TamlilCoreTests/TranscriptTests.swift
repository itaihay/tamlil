import Testing

import TamlilCore

/// Specify how a Transcript is written out as text.
@Suite struct TranscriptTests {
  /// Guard the form a person reads: one Segment per line, each prefixed
  /// with the time at which it starts.
  @Test func writesOneLinePerSegmentPrefixedWithItsStartTime() {
    let transcript = Transcript(segments: [
      Segment(start: 3.2, end: 5, text: "שלום, מה שלומך?"),
      Segment(start: 62.9, end: 70, text: "הכול טוב."),
    ])

    #expect(
      transcript.text(includingTimestamps: true) == """
        [0:03] שלום, מה שלומך?
        [1:02] הכול טוב.
        """)
  }

  /// Guard the rollover past an hour, where minutes alone would read as a
  /// time early in the Recording.
  @Test func writesHoursOnceARecordingPassesOneHour() {
    let transcript = Transcript(segments: [
      Segment(start: 3599, end: 3600, text: "לפני"),
      Segment(start: 3765, end: 3770, text: "אחרי"),
    ])

    #expect(
      transcript.text(includingTimestamps: true) == """
        [59:59] לפני
        [1:02:45] אחרי
        """)
  }

  /// Guard the form for the Shortcuts action's switch: the same lines,
  /// with nothing but the text.
  @Test func writesOnlyTheTextWhenTimestampsAreLeftOut() {
    let transcript = Transcript(segments: [
      Segment(start: 3.2, end: 5, text: "שלום, מה שלומך?"),
      Segment(start: 3765, end: 3770, text: "הכול טוב."),
    ])

    #expect(
      transcript.text(includingTimestamps: false) == """
        שלום, מה שלומך?
        הכול טוב.
        """)
  }

  /// Guard what another app is given to write a Summary by: the instructions, with every place
  /// filled in, and below them the lines as they are on screen.
  @Test(arguments: [true, false])
  func writesTheInstructionsForASummaryAboveTheText(includingTimestamps: Bool) {
    let transcript = Transcript(segments: [
      Segment(start: 3.2, end: 5, text: "שלום, {הטקסט}?"),
      Segment(start: 62.9, end: 70, text: "הכול טוב."),
    ])
    let text = transcript.lines().textWithSummaryInstructions(includingTimestamps: includingTimestamps)
    let lines = transcript.text(includingTimestamps: includingTimestamps)

    #expect(text.hasPrefix("סכם בעברית"))
    #expect(text.contains("עד 100 מילים, ועד 5 שורות"))
    #expect(text.hasSuffix("\n<תמלול>\n\(lines)\n</תמלול>"))
    #expect(!text.dropLast(lines.count + 10).contains("{"))
  }

  /// Guard that showing the timestamps does not ask for a longer Summary.
  @Test func doesNotCountTimestampsAsWordsOfTheText() {
    let segment = Segment(start: 0, end: 1, text: "מילה")
    let transcript = Transcript(segments: Array(repeating: segment, count: 600))
    #expect(
      transcript.lines().textWithSummaryInstructions(includingTimestamps: true)
        .contains("עד 100 מילים"))
  }
}
