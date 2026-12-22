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
}
