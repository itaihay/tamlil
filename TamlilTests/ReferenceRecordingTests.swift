import AVFoundation
import Foundation
import Testing
import os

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
  ///
  /// The voice message is one that WhatsApp saved, Opus in an Ogg file.
  @Test(arguments: [("reference", "m4a"), ("whatsapp-voice-message", "opus")])
  func transcribesRealSpeechWithinTolerance(name: String, format: String) async throws {
    let recording = try #require(fixtures.url(forResource: name, withExtension: format))
    let expected = try String(
      contentsOf: #require(fixtures.url(forResource: name, withExtension: "txt")),
      encoding: .utf8)

    let text = try await Transcriber(recognizer: SpeechModel.bundled()).transcribe(recording)
      .text(includingTimestamps: false)

    let errorRate = wordErrorRate(of: text, against: expected)
    #expect(errorRate <= Self.tolerance, "Transcribed: \(text)")
  }

  /// Guard that the voice message can be played too, by the player's own way of reading it.
  @MainActor @Test func tellsThePlayerHowLongAVoiceMessageIs() async throws {
    let recording = try #require(
      fixtures.url(forResource: "whatsapp-voice-message", withExtension: "opus"))

    let length = try #require(await SystemAudio().length(of: recording))

    #expect((10.2...10.5).contains(length))
  }

  /// Guard the times of words with the real engine: every Segment has them, they
  /// give exactly its text, and they never go back or leave the Segment.
  @Test func timesEveryWordOfTheReferenceRecording() async throws {
    let recording = try #require(fixtures.url(forResource: "reference", withExtension: "m4a"))

    let transcript = try await Transcriber(recognizer: SpeechModel.bundled())
      .transcribe(recording)

    #expect(transcript.hasWordTimes)
    for segment in transcript.segments {
      let words = segment.words ?? []
      let starts = words.map(\.start)
      #expect(words.map(\.text).joined() == segment.text)
      #expect(starts == starts.sorted(), "\(segment)")
      #expect(starts.allSatisfy { segment.start <= $0 && $0 <= segment.end }, "\(segment)")
    }
    // Guards against words that were never told apart, or all given one time.
    let longest = try #require(transcript.segments.max { $0.text.count < $1.text.count }?.words)
    #expect(Set(longest.map(\.start)).count > longest.count / 2, "\(longest)")
  }

  /// Guard live text with the real engine: following a Transcription leaves
  /// its Transcript as it was, no Segment reported as ended ever changes,
  /// and words appear before their Segment has ended.
  @Test func reportsLiveTextWithoutChangingTheTranscript() async throws {
    let recording = try #require(fixtures.url(forResource: "reference", withExtension: "m4a"))
    let transcriber = try Transcriber(recognizer: SpeechModel.bundled())
    let reported = OSAllocatedUnfairLock<[LiveText]>(initialState: [])

    let unfollowed = try await transcriber.transcribe(recording)
    let followed = try await transcriber.transcribe(
      recording,
      following: { update in reported.withLock { $0.append(update.text) } })

    #expect(followed == unfollowed)
    let live = reported.withLock { $0 }
    #expect(live.contains { $0.unfinished != nil })
    for text in live {
      #expect(text.segments == Array(followed.segments.prefix(text.segments.count)))
    }
  }

  /// Guard words with the real engine: those that are said come out as they are written, and those
  /// that are not, in whatever letters, leave what is said nearly as it was. Without words, the
  /// Transcript is the same before and after.
  @Test func isHelpedByWordsWithoutHearingThemEverywhere() async throws {
    let recording = try #require(fixtures.url(forResource: "reference", withExtension: "m4a"))
    let expected = try String(
      contentsOf: #require(fixtures.url(forResource: "reference", withExtension: "txt")),
      encoding: .utf8)
    let transcriber = try Transcriber(recognizer: SpeechModel.bundled())
    let unhelped = try await transcriber.transcribe(recording)

    let helped = try await transcriber.transcribe(
      recording,
      helpedBy: [
        "ביהולדר", "אלדריץ' בלאסט", "אינישיאטיב", "שָׁלוֹם", "Eldritch/Blast: #3 @", "魔法 🐉",
      ])

    let text = helped.text(includingTimestamps: false)
    #expect(helped.hasWordTimes)
    #expect(wordErrorRate(of: text, against: expected) <= Self.tolerance, "Transcribed: \(text)")
    #expect(
      wordErrorRate(of: text, against: unhelped.text(includingTimestamps: false)) <= 0.05,
      "Transcribed: \(text)")
    #expect(!text.contains("ביהולדר"))
    #expect(try await transcriber.transcribe(recording) == unhelped)
  }

  /// Guard the larger model, which is not part of the app: it makes fewer mistakes than the
  /// tolerance of the other, every word has its time, nothing is made up in the silence that
  /// follows, and nothing is heard where nobody speaks.
  ///
  /// This runs only if `TEST_RUNNER_LARGER_SPEECH_MODEL` names a folder with its two files, and
  /// takes minutes in the simulator, which has no GPU for it.
  @Test(.enabled(if: largerModel != nil))
  func transcribesTheReferenceRecordingWithTheLargerModel() async throws {
    let folder = try #require(largerModel)
    let recording = try #require(fixtures.url(forResource: "reference", withExtension: "m4a"))
    let expected = try String(
      contentsOf: #require(fixtures.url(forResource: "reference", withExtension: "txt")),
      encoding: .utf8)
    let transcriber = Transcriber(
      recognizer: try SpeechModel(
        weights: folder.appending(path: SpeechModelOption.weights),
        voices: folder.appending(path: SpeechModelOption.voices), mayUseGPU: { false }))
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    let transcript = try await transcriber.transcribe(recording) { fraction in
      reported.withLock { $0.append(fraction) }
    }

    let errorRate = wordErrorRate(of: transcript.text(includingTimestamps: false), against: expected)
    print("The larger model's error rate is \(errorRate): \(transcript)")
    #expect(errorRate <= 0.08, "Transcribed: \(transcript)")
    #expect(transcript.hasWordTimes)
    for segment in transcript.segments {
      let words = segment.words ?? []
      let starts = words.map(\.start)
      #expect(words.map(\.text).joined() == segment.text)
      #expect(starts == starts.sorted(), "\(segment)")
      #expect(starts.allSatisfy { segment.start <= $0 && $0 <= segment.end }, "\(segment)")
    }
    // It goes on while a stretch is being heard, for a bar that moves.
    let fractions = reported.withLock { $0 }
    #expect(fractions == fractions.sorted())
    #expect(Set(fractions).count > 20)

    let silence = try writeRecording([Float](repeating: 0, count: 48_000))
    defer { try? FileManager.default.removeItem(at: silence) }
    #expect(try await transcriber.transcribe(silence).segments.isEmpty)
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

    let transcript = try await Transcriber(recognizer: SpeechModel.bundled())
      .transcribe(recording)

    #expect(transcript.segments.isEmpty, "Transcribed: \(transcript)")
  }

  /// Guard the timing of Segments with the real engine, which restarts its
  /// clock at every pause: when the reference Recording is heard twice with
  /// a pause between, no Segment bridges the pause, and the second hearing
  /// is placed exactly one Recording and one pause after the first.
  @Test func placesSegmentsAfterAPauseByTheTimeSinceTheStartOfTheRecording() async throws {
    let reference = try #require(fixtures.url(forResource: "reference", withExtension: "m4a"))
    let speech = try samples(of: reference)
    let pause = 3.0
    let silence = [Float](repeating: 0, count: Int(pause * Double(Block.sampleRate)))
    let recording = try writeRecording(speech + silence + speech)
    defer { try? FileManager.default.removeItem(at: recording) }

    let segments = try await Transcriber(recognizer: SpeechModel.bundled()).transcribe(recording)
      .segments

    let length = Double(speech.count) / Double(Block.sampleRate)
    let first = segments.filter { $0.end <= length + pause / 2 }
    let second = segments.filter { $0.start >= length + pause / 2 }
    #expect(first.count + second.count == segments.count, "A Segment bridges the pause")
    #expect(segments.allSatisfy { $0.start <= $0.end })
    #expect(segments.map(\.start) == segments.map(\.start).sorted())

    let firstStart = try #require(first.first?.start)
    let secondStart = try #require(second.first?.start)
    #expect(abs(secondStart - firstStart - (length + pause)) < 0.25, "\(segments)")
    #expect(try #require(second.first).text.hasPrefix("בוקר"))
  }
}

/// Decode all of `recording` into 16 kHz mono samples.
private func samples(of recording: URL) throws -> [Float] {
  let reader = try BlockReader(recording: recording, blockLength: Block.sampleRate)
  var samples: [Float] = []
  while let block = try reader.nextBlock() {
    samples += block.samples
  }
  return samples
}

/// Write 16 kHz mono `samples` as a WAV Recording and return where it is.
private func writeRecording(_ samples: [Float]) throws -> URL {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString)
    .appendingPathExtension("wav")
  let format = try #require(
    AVAudioFormat(standardFormatWithSampleRate: Double(Block.sampleRate), channels: 1))
  let buffer = try #require(
    AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
  buffer.frameLength = buffer.frameCapacity
  samples.withUnsafeBufferPointer { source in
    buffer.floatChannelData![0].update(from: source.baseAddress!, count: samples.count)
  }
  try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
  return url
}

/// The folder of the larger speech model, if there is one to test with.
private let largerModel = ProcessInfo.processInfo.environment["LARGER_SPEECH_MODEL"]
  .map { URL(filePath: $0) }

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
