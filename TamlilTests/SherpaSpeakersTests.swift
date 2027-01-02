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
  /// On a computer it is 14%, and 13% in three Stretches: short answers given at once go to the
  /// wrong Speaker, and so does one side of what two say together.
  private static let speechTolerance = 0.25

  /// The share of the words that may be in a line of the wrong Speaker.
  ///
  /// On a computer it is 7%, 6% in three Stretches, and up to 8% when the Recording is shifted a
  /// little: a few answers in which the models hear no change, and the end of a turn that they give
  /// to another voice.
  private static let wordTolerance = 0.15

  /// Guard an app that was built before the models were fetched.
  @Test func refusesADirectoryWithoutModelFiles() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let speakers = SherpaSpeakers(directory: directory, models: .bundled)

    await #expect(
      throws: SherpaSpeakers.EngineError.missingFile(ModelFile.speakerSegmentation.rawValue)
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

  /// Guard the whole path from a Recording to its labels, with the Recording as the one Stretch
  /// that it is, and forced into three.
  @MainActor
  @Test(arguments: [Stretch.length, 45])
  func labelsTheScriptedConversationWithinTolerance(
    inStretchesOf stretchLength: TimeInterval
  ) async throws {
    let fixtures = Bundle(for: BundleAnchor.self)
    let recording = try #require(
      fixtures.url(forResource: "conversation", withExtension: "m4a"))
    let marks = try marks(
      in: #require(fixtures.url(forResource: "conversation", withExtension: "tsv")))
    let transcriber = try Transcriber(recognizer: SpeechModel.bundled())
    let line = Line(
      speakers: SherpaSpeakers.bundled(), stretchLength: stretchLength, model: { .bundled }
    ) { _ in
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
    let lines = transcribed.transcript.lines(labelledBy: labelling)
    // The speech model hears hardly a pause, so without splitting there are only 7. On a computer
    // there are 23, for 24 turns.
    #expect(lines.count >= 2 * segments.count, "\(lines)")
    #expect(
      lines.map(\.text).joined().filter { !$0.isWhitespace }
        == segments.map(\.text).joined().filter { !$0.isWhitespace })

    let words = segments.flatMap { $0.words ?? [] }
    let wrong = zip(words, speakers(ofWordsIn: lines, words: words)).count { word, speaker in
      !self.speakers(at: word.start, in: marks).contains(speaker)
    }
    #expect(!words.isEmpty)
    #expect(Double(wrong) <= Self.wordTolerance * Double(words.count), "\(lines)")
  }

  /// Return the number of the Speaker in whose line each of `words` is, or 0 for one without.
  ///
  /// A line does not tell the times of its words, so they are found by counting letters: the
  /// `lines` have those of the `words`, in the same order.
  private func speakers(ofWordsIn lines: [SpokenLine], words: [Word]) -> [Int] {
    let letters = lines.flatMap { line in
      line.text.filter { !$0.isWhitespace }.map { _ in line.speaker?.number ?? 0 }
    }
    var place = 0
    return words.map { word in
      defer { place += word.text.count { !$0.isWhitespace } }
      return letters.indices.contains(place) ? letters[place] : 0
    }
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

  /// Return who says a word that was recognized at `time`: whoever started last before it, since
  /// words are timed late, or both if two did. One who only speaks while another goes on does not
  /// count.
  private func speakers(at time: Double, in marks: [Mark]) -> Set<Int> {
    let turns = marks.filter { mark in
      !marks.contains { $0.start < mark.start && mark.end < $0.end }
    }
    guard let start = turns.map(\.start).filter({ $0 <= time }).max() else { return [] }
    return Set(turns.filter { $0.start == start }.map(\.speaker))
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
