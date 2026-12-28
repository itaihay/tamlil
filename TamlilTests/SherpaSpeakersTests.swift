import Foundation
import Testing

@testable import Tamlil
import TamlilCore
import TamlilEngine

/// Specify Speaker Detection with the real models, on the scripted conversation of three people
/// in `fixtures`.
///
/// These tests need the model files: run `scripts/fetch-model.sh` first.
@Suite struct SherpaSpeakersTests {
  /// The share of the marked speech for which the right Speaker may be missing.
  ///
  /// On a computer it is 14%: short answers given at once go to the wrong Speaker, and so does one
  /// side of what two say together.
  private static let speechTolerance = 0.25

  /// The share of the lines that may have the wrong label.
  ///
  /// On a computer it is one of 7. The conversation has hardly a pause, so each line has several
  /// Speakers, and in that one three talk for about equally long.
  private static let lineTolerance = 0.34

  /// Guard an app that was built before the models were fetched.
  @Test func refusesADirectoryWithoutModelFiles() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let speakers = SherpaSpeakers(directory: directory, models: .bundled)

    await #expect(
      throws: SherpaSpeakers.EngineError.missingFile(SherpaSpeakers.segmentationFile)
    ) {
      try await speakers.voices(in: [0]) { _ in }
    }
  }

  /// Guard the engine against taking silence for a voice.
  @Test func hearsNobodyInSilence() async throws {
    let silence = [Float](repeating: 0, count: 20 * Block.sampleRate)
    let heard = try await SherpaSpeakers.bundled().voices(in: silence) { _ in }
    #expect(heard == StretchVoices(turns: [], embeddings: []))
  }

  /// Guard the whole path from a Recording to its labels.
  @MainActor
  @Test func labelsTheScriptedConversationWithinTolerance() async throws {
    let fixtures = Bundle(for: BundleAnchor.self)
    let recording = try #require(
      fixtures.url(forResource: "conversation", withExtension: "m4a"))
    let marks = try marks(
      in: #require(fixtures.url(forResource: "conversation", withExtension: "tsv")))
    let transcriber = try Transcriber(recognizer: SpeechModel.bundled())
    let line = Line(speakers: SherpaSpeakers.bundled(), model: { .bundled }) { _ in
      transcriber
    }

    let work = line.transcribe(
      recording, .atEnd, for: .shortcut, speakers: SpeakerRequest(isOn: true))
    var fractions: [Double] = []
    for await update in work.updates where update.transcript != nil {
      fractions.append(update.fraction)
    }
    guard case .finished(let transcribed) = await work.ending,
      case .found(let labelling) = transcribed.speakers
    else {
      Issue.record("No Speakers were detected")
      return
    }

    // The engine tells often how far it is, which keeps the background task alive.
    #expect(fractions.count > 20)
    #expect(fractions == fractions.sorted())

    let found = Set(labelling.turns.map(\.voice)).count
    #expect(abs(found - 3) <= 1, "Found \(found) Speakers")

    // The Speakers are marked in the order they appear, and the voices numbered so.
    let numbers = Dictionary(
      labelling.turns.map(\.voice).uniqued().enumerated().map { ($0.element, $0.offset + 1) },
      uniquingKeysWith: { first, _ in first })
    let step = 0.05
    var (marked, right) = (0, 0)
    for mark in marks {
      for time in stride(from: mark.start, to: mark.end, by: step) {
        marked += 1
        if labelling.turns.contains(where: {
          $0.start <= time && time < $0.end && numbers[$0.voice] == mark.speaker
        }) {
          right += 1
        }
      }
    }
    let missing = 1 - Double(right) / Double(marked)
    #expect(missing <= Self.speechTolerance, "\(labelling.turns)")

    let segments = transcribed.transcript.segments
    let labels = transcribed.transcript.lines(labelledBy: labelling).map { $0.speaker?.label }
    let wrong = zip(segments, labels).count { segment, label in
      label != "דובר \(mainSpeaker(of: segment, in: marks))"
    }
    #expect(!segments.isEmpty)
    #expect(
      Double(wrong) <= Self.lineTolerance * Double(segments.count), "Labelled: \(labels)")
  }

  /// One row of the table of who speaks when.
  private struct Mark {
    let start: Double
    let end: Double
    let speaker: Int
  }

  /// Read the table in `file`, whose first row names its columns: start, end, speaker and words.
  private func marks(in file: URL) throws -> [Mark] {
    try String(contentsOf: file, encoding: .utf8).split(separator: "\n").dropFirst().map { row in
      let columns = row.split(separator: "\t")
      return Mark(
        start: try #require(Double(columns[0])), end: try #require(Double(columns[1])),
        speaker: try #require(Int(columns[2])))
    }
  }

  /// Return who talks for most of `segment` by the `marks`.
  private func mainSpeaker(of segment: Segment, in marks: [Mark]) -> Int {
    var lengths: [Int: Double] = [:]
    for mark in marks {
      let length = min(mark.end, segment.end) - max(mark.start, segment.start)
      if length > 0 { lengths[mark.speaker, default: 0] += length }
    }
    return lengths.max { $0.value < $1.value }?.key ?? 0
  }
}

extension Sequence where Element: Hashable {
  /// Return each element once, where it first comes.
  fileprivate func uniqued() -> [Element] {
    var seen: Set<Element> = []
    return filter { seen.insert($0).inserted }
  }
}

/// Anchor the lookup of the test bundle, which holds the fixtures.
private final class BundleAnchor {}
