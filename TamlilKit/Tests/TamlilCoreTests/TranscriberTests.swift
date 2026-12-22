import Foundation
import Testing

import TamlilCore

/// What a fake recognizer was asked to do, in the order it was asked.
private enum Request: Equatable {
  case accept(Block)
  case finish
}

/// Stand in for the speech engine: note every request, and answer with a
/// scripted text when the audio is declared finished.
private final class FakeRecognizer: Recognizer {
  let script: String
  private(set) var requests: [Request] = []

  /// Create a recognizer that will report having heard `script`.
  init(saying script: String = "") {
    self.script = script
  }

  /// Start one stream that reports to this recognizer.
  func makeStream() -> FakeStream {
    FakeStream(recognizer: self)
  }

  /// Note one request made of a stream.
  fileprivate func note(_ request: Request) {
    requests.append(request)
  }

  /// Every Block accepted so far, in order.
  var acceptedBlocks: [Block] {
    requests.compactMap { request in
      if case .accept(let block) = request { block } else { nil }
    }
  }
}

/// Relay what one stream is asked to the fake recognizer that started it.
private struct FakeStream: RecognizerStream {
  let recognizer: FakeRecognizer

  /// Note the Block, as the engine would decode it.
  func accept(_ block: Block) {
    recognizer.note(.accept(block))
  }

  /// Note the end of the audio and report the scripted text.
  func finish() -> String {
    recognizer.note(.finish)
    return recognizer.script
  }
}

/// Specify how a Transcription drives a recognizer over one Recording.
@Suite struct TranscriberTests {
  /// Guard the point of it all: what the recognizer heard is the Transcript.
  @Test func returnsTheTextTheRecognizerHeard() throws {
    let recording = try writeRecording(
      channels: [tone(frequency: 440, seconds: 0.5, sampleRate: 16_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer(saying: "בוקר טוב")

    let text = try Transcriber(recognizer: recognizer).transcribe(recording)

    #expect(text == "בוקר טוב")
  }

  /// Guard what the model needs to transcribe a Recording to its last word:
  /// all of the audio in order, then 1.5 s of silence, and only then the end.
  @Test func feedsTheRecordingInBlocksThenOneAndAHalfSecondsOfSilence() throws {
    let speech = tone(frequency: 440, seconds: 2.5, sampleRate: 16_000)
    let recording = try writeRecording(channels: [speech], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let recognizer = FakeRecognizer()

    _ = try Transcriber(recognizer: recognizer).transcribe(recording)

    let silence = [Float](repeating: 0, count: 24_000)
    #expect(recognizer.acceptedBlocks.flatMap(\.samples) == speech + silence)
    #expect(recognizer.acceptedBlocks.prefix(3).map(\.samples.count) == [16_000, 16_000, 8_000])
    #expect(recognizer.acceptedBlocks.allSatisfy { $0.samples.count <= 16_000 })
    #expect(recognizer.requests.last == .finish)
    #expect(recognizer.requests.count { $0 == .finish } == 1)
  }
}
