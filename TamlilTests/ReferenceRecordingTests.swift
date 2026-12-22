import AVFoundation
import Foundation
import Testing

@testable import Tamlil
import TamlilCore
import TamlilEngine

/// Specify that the whole path, from a Recording on disk to its text, works
/// with the real speech model.
///
/// These tests need the model files: run `scripts/fetch-model.sh` first.
@Suite struct ReferenceRecordingTests {
  /// The share of the expected Transcript's words that may come out wrong.
  ///
  /// The model's card states a word error rate of 5.3% on clean speech, and
  /// warns that it spells English words letter by letter and writes numbers
  /// now as words, now as digits. The reference Recording has one of each,
  /// so the tolerance leaves room for both on top of ordinary errors.
  private static let tolerance = 0.15

  /// Guard the transcription of real Hebrew speech, within a tolerance and
  /// not word for word, because the model's Transcripts are not stable enough
  /// to pin exactly.
  @Test func transcribesTheReferenceRecordingWithinTolerance() async throws {
    let recording = try #require(fixtures.url(forResource: "reference", withExtension: "m4a"))
    let expected = try String(
      contentsOf: #require(fixtures.url(forResource: "reference", withExtension: "txt")),
      encoding: .utf8)

    let text = try await Transcriber(recognizer: SpeechModel.bundled()).transcribe(recording)

    let errorRate = wordErrorRate(of: text, against: expected)
    #expect(errorRate <= Self.tolerance, "Transcribed: \(text)")
  }

  /// Guard what "No speech found." rests on: the model itself hears nothing
  /// in silence, so that the Transcript of a silent Recording is empty.
  @Test func transcribesASilentRecordingToAnEmptyTranscript() async throws {
    let recording = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("wav")
    defer { try? FileManager.default.removeItem(at: recording) }
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let silence = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000))
    silence.frameLength = silence.frameCapacity
    // Scoped so that the file is closed, and so complete, before it is read.
    do {
      try AVAudioFile(forWriting: recording, settings: format.settings).write(from: silence)
    }

    let text = try await Transcriber(recognizer: SpeechModel.bundled()).transcribe(recording)

    #expect(text.isEmpty, "Transcribed: \(text)")
  }
}

/// Anchor the lookup of the test bundle, which holds the fixtures.
private final class BundleAnchor {}

/// The bundle that the repository's `fixtures` directory is copied into.
private var fixtures: Bundle { Bundle(for: BundleAnchor.self) }

/// Split text into the words that are compared, ignoring punctuation.
private func words(of text: String) -> [String] {
  text.components(separatedBy: CharacterSet.punctuationCharacters).joined()
    .split(whereSeparator: \.isWhitespace).map(String.init)
}

/// Return the word error rate of `hypothesis`: the fewest word
/// substitutions, insertions and deletions that turn it into `reference`,
/// as a share of the reference's word count.
private func wordErrorRate(of hypothesis: String, against reference: String) -> Double {
  let reference = words(of: reference)
  let hypothesis = words(of: hypothesis)

  // Levenshtein distance over words, keeping one row of the table.
  var distances = Array(0...hypothesis.count)
  for (row, expected) in reference.enumerated() {
    var diagonal = distances[0]
    distances[0] = row + 1
    for (column, actual) in hypothesis.enumerated() {
      let substitution = diagonal + (expected == actual ? 0 : 1)
      diagonal = distances[column + 1]
      distances[column + 1] = min(substitution, distances[column] + 1, diagonal + 1)
    }
  }
  return Double(distances[hypothesis.count]) / Double(reference.count)
}
