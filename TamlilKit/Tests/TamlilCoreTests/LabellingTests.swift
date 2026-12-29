import Foundation
import TamlilCore
import Testing

/// Specify how the lines of a Transcript are worked out from it and a Labelling.
@Suite struct LabellingTests {
  private let models = SpeakerModels(
    segmentation: ModelID(repository: "owner/turns", commit: "1", variant: "int8"),
    embedding: ModelID(repository: "owner/voices", commit: "1", variant: "resnet"))

  private let transcript = Transcript(segments: [
    Segment(start: 3.2, end: 6, text: "שלום"),
    Segment(start: 7, end: 9, text: "היי, מה נשמע?"),
    Segment(start: 3725, end: 3727, text: "להתראות"),
  ])

  private func labels(_ turns: [SpeakerTurn], in transcript: Transcript? = nil) -> [String?] {
    (transcript ?? self.transcript).lines(labelledBy: Labelling(models: models, turns: turns))
      .map { $0.speaker?.label }
  }

  // MARK: Who says a line

  @Test func givesEachLineToTheSpeakerWhoTalksForMostOfIt() {
    let turns = [
      SpeakerTurn(start: 3, end: 4, voice: 0), SpeakerTurn(start: 4, end: 7.5, voice: 1),
      SpeakerTurn(start: 7.5, end: 10, voice: 0), SpeakerTurn(start: 3725, end: 3727, voice: 1),
    ]
    #expect(labels(turns) == ["דובר 1", "דובר 2", "דובר 1"])
  }

  /// Guard one who pauses: it is all of their time that counts, and not their longest turn.
  @Test func addsUpTheTurnsOfASpeaker() {
    let turns = [
      SpeakerTurn(start: 3.2, end: 4.2, voice: 5), SpeakerTurn(start: 4.2, end: 5.0, voice: 2),
      SpeakerTurn(start: 5.2, end: 6, voice: 2),
    ]
    let line = transcript.lines(labelledBy: Labelling(models: models, turns: turns))[0]
    #expect(line.speaker?.voice == 2)
  }

  /// Guard words that the speaker models took for no speech, and a line of a single word, which
  /// has no length: somebody said them, most likely who was heard closest by.
  @Test func givesALineInWhichNobodyWasHeardToTheClosestSpeaker() {
    let turns = [
      SpeakerTurn(start: 0, end: 3, voice: 0), SpeakerTurn(start: 11, end: 12, voice: 1),
    ]
    #expect(labels(turns) == ["דובר 1", "דובר 2", "דובר 2"])
    let word = Transcript(segments: [Segment(start: 11.5, end: 11.5, text: "כן")])
    #expect(labels(turns, in: word) == ["דובר 1"])
  }

  // MARK: Numbers

  /// Guard the order a reader sees: not that of the engine, nor that of who was heard first.
  @Test func numbersSpeakersByTheirFirstLine() {
    let turns = [
      SpeakerTurn(start: 0, end: 3.4, voice: 2), SpeakerTurn(start: 3.2, end: 6, voice: 7),
      SpeakerTurn(start: 7, end: 9, voice: 0), SpeakerTurn(start: 3725, end: 3727, voice: 2),
    ]
    #expect(labels(turns) == ["דובר 1", "דובר 2", "דובר 3"])
  }

  @Test func labelsARecordingWithOneSpeakerToo() {
    let labels = labels([SpeakerTurn(start: 0, end: 4000, voice: 0)])
    #expect(labels == ["דובר 1", "דובר 1", "דובר 1"])
  }

  @Test func leavesLinesWithoutASpeakerWhenNobodyWasHeard() {
    #expect(labels([]) == [nil, nil, nil])
  }

  // MARK: What is copied and shared

  /// Guard what another app is given to write a Summary by: it is told who says what, and is not
  /// asked for a longer Summary for it.
  @Test func givesTheSpeakersToAnotherAppForASummaryWithoutCountingThemAsWords() {
    let speaker = Speaker(voice: 0, number: 1)
    let lines = Array(repeating: SpokenLine(start: 0, speaker: speaker, text: "מילה"), count: 600)
    let text = lines.textWithSummaryInstructions(includingTimestamps: false)

    #expect(text.hasSuffix("\nדובר 1: מילה\n</תמלול>"))
    #expect(text.contains("עד 100 מילים"))
  }

  @Test func writesTheSpeakerAfterTheTime() {
    let lines = transcript.lines(
      labelledBy: Labelling(models: models, turns: [SpeakerTurn(start: 0, end: 4000, voice: 0)]))
    #expect(
      lines.text(includingTimestamps: true)
        == "[0:03] דובר 1: שלום\n[0:07] דובר 1: היי, מה נשמע?\n[1:02:05] דובר 1: להתראות")
    #expect(
      lines.text(includingTimestamps: false)
        == "דובר 1: שלום\nדובר 1: היי, מה נשמע?\nדובר 1: להתראות")
  }

  /// Guard a Transcript without Speakers, and one whose labels are hidden.
  @Test(arguments: [true, false])
  func writesUnlabelledLinesAsTheTranscriptDoes(includingTimestamps: Bool) {
    #expect(
      transcript.lines().text(includingTimestamps: includingTimestamps)
        == transcript.text(includingTimestamps: includingTimestamps))
  }

  // MARK: What goes by the lines

  /// Guard a search against finding the label, which nobody said.
  @Test func searchesOnlyWhatWasSaid() throws {
    let lines = [
      SpokenLine(start: 0, speaker: Speaker(voice: 0, number: 1), text: "דיבר הדובר"),
      SpokenLine(start: 2, speaker: Speaker(voice: 1, number: 2), text: "כן"),
    ]
    let words = try #require(SearchWords("דובר"))
    let matches = SearchableTranscript(lines).matches(of: words)
    #expect(matches.map { $0.parts.map(\.segment) } == [[0]])
  }

  @Test func findsTheLineThatIsHeard() {
    let lines = transcript.lines()
    #expect(lines.index(heardAt: 3) == nil)
    #expect(lines.index(heardAt: 8) == 1)
  }
}
