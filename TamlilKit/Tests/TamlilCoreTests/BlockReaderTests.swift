import Foundation
import Testing

import TamlilCore

/// Specify how a Recording is cut into the Blocks the recognizer is fed.
@Suite struct BlockReaderTests {
  /// Guard the cutting itself: full Blocks in order, then whatever is left.
  @Test func cutsARecordingIntoFullBlocksAndAFinalShortBlock() throws {
    let samples = (0..<40_000).map { Float($0 % 1_000) / 1_000 }
    let recording = try writeRecording(channels: [samples], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }

    let blocks = try allBlocks(of: recording, blockLength: 16_000)

    #expect(blocks.map(\.samples.count) == [16_000, 16_000, 8_000])
    #expect(blocks.flatMap(\.samples) == samples)
  }

  /// Guard the conversion to the rate the recognizer expects: one second of
  /// audio must stay one second, at the same pitch, whatever rate it was
  /// recorded at.
  @Test func resamplesARecordingTo16kHzKeepingItsDurationAndPitch() throws {
    let left = tone(frequency: 440, seconds: 2.5, sampleRate: 48_000)
    let recording = try writeRecording(channels: [left, left], sampleRate: 48_000)
    defer { try? FileManager.default.removeItem(at: recording) }

    let blocks = try allBlocks(of: recording, blockLength: 16_000)
    let samples = blocks.flatMap(\.samples)

    #expect(blocks.dropLast().map(\.samples.count) == [16_000, 16_000])
    // A resampler may trim a few milliseconds at the very end.
    #expect((39_800...40_000).contains(samples.count))
    // A 440 Hz tone crosses zero upwards 440 times a second: 880 in the
    // first two seconds.
    #expect((878...882).contains(upwardZeroCrossings(in: samples.prefix(32_000))))
    #expect((0.45...0.55).contains(samples.prefix(32_000).max()!))
  }

  /// Guard the mix to one channel: speech present on either side of a stereo
  /// Recording must reach the recognizer.
  @Test(arguments: [0, 1])
  func keepsWhatIsHeardOnEitherChannelOfAStereoRecording(speakingChannel: Int) throws {
    let speech = tone(frequency: 440, seconds: 1, sampleRate: 16_000)
    var channels = [[Float]](repeating: [Float](repeating: 0, count: speech.count), count: 2)
    channels[speakingChannel] = speech
    let recording = try writeRecording(channels: channels, sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }

    let samples = try allBlocks(of: recording, blockLength: 16_000).flatMap(\.samples)

    #expect(samples.count == 16_000)
    #expect(samples.max()! > 0.2)
  }

  /// Guard a voice message as WhatsApp saves it, Opus in an Ogg file. The system reports an
  /// error for its last packet, a single byte of silence, and all before that is to be read.
  @Test func readsAVoiceMessageToItsEnd() throws {
    let samples = try allBlocks(of: voiceMessage, blockLength: 16_000).flatMap(\.samples)

    #expect((164_000...166_000).contains(samples.count))
    #expect(samples.max()! > 0.2)
  }

  /// Guard a voice message with a damaged part: it fails, and does not pass for one that is
  /// shorter. Its end is also missing, but far more of it than the last packet.
  @Test func failsOnAVoiceMessageWithADamagedPart() throws {
    var contents = try Data(contentsOf: voiceMessage)
    contents.replaceSubrange(11_000..<11_800, with: Data(count: 800))
    let recording = try writeFile(contents, extension: "opus")
    defer { try? FileManager.default.removeItem(at: recording) }

    #expect(throws: (any Error).self) { try allBlocks(of: recording, blockLength: 16_000) }
  }

  /// Guard a voice message of which only the headers are left: the system opens it, and it is
  /// refused at once rather than taken for one without speech.
  @Test func refusesAVoiceMessageWithoutAnyAudio() throws {
    let recording = try writeFile(Data(contentsOf: voiceMessage).prefix(99), extension: "opus")
    defer { try? FileManager.default.removeItem(at: recording) }

    #expect(throws: (any Error).self) {
      try BlockReader(recording: recording, blockLength: 16_000)
    }
  }
}

/// The voice message in the repository's `fixtures`, as WhatsApp saved it.
private let voiceMessage = URL(filePath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appending(path: "fixtures/whatsapp-voice-message.opus")

/// Write `contents` to a new temporary file and return where it is.
private func writeFile(_ contents: Data, extension: String) throws -> URL {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString).appendingPathExtension(`extension`)
  try contents.write(to: url)
  return url
}

/// Read every Block of `recording`, in order.
private func allBlocks(of recording: URL, blockLength: Int) throws -> [Block] {
  let reader = try BlockReader(recording: recording, blockLength: blockLength)
  var blocks: [Block] = []
  while let block = try reader.nextBlock() {
    blocks.append(block)
  }
  return blocks
}

/// Count the places where a signal goes from negative to non-negative.
private func upwardZeroCrossings(in samples: some Collection<Float>) -> Int {
  zip(samples, samples.dropFirst()).count { $0 < 0 && $1 >= 0 }
}
