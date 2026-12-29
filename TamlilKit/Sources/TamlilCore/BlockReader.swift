import AVFoundation

/// Hold a fixed-length slice of a Recording's audio, as 16 kHz mono samples.
///
/// Blocks are the only form in which audio reaches a recognizer, which is
/// what keeps the memory a Transcription needs independent of how long the
/// Recording is.
public struct Block: Equatable, Sendable {
  /// The sample rate of every Block, in hertz.
  public static let sampleRate = 16_000

  public let samples: [Float]

  /// Wrap samples that are already 16 kHz mono.
  public init(samples: [Float]) {
    self.samples = samples
  }
}

/// Read a Recording from start to end as Blocks.
///
/// Only about one Block of audio is decoded at any moment, so a Recording of
/// any length can be read in constant memory.
public final class BlockReader {
  private let file: AVAudioFile
  private let converter: AVAudioConverter
  private let converted: AVAudioPCMBuffer
  private let blockLength: Int

  /// Decoded samples not yet handed out, always fewer than two Blocks' worth.
  private var pending: [Float] = []
  private var isExhausted = false

  /// How many samples have been handed out in Blocks so far.
  private var samplesRead = 0

  /// How long the Recording is in seconds, or `nil` if the file does not tell.
  var length: TimeInterval? {
    let length = Double(file.length) / file.processingFormat.sampleRate
    return length > 0 && length.isFinite ? length : nil
  }

  /// The fraction of the Recording handed out in Blocks so far, from 0 to 1.
  ///
  /// It is what a Transcription reports as its progress. Short of the end it
  /// is an estimate, because the Recording's length is known only in its own
  /// sample rate.
  var fractionRead: Double {
    if isExhausted, pending.isEmpty { return 1 }
    let expected =
      Double(file.length) * Double(Block.sampleRate) / file.processingFormat.sampleRate
    return expected > 0 ? min(1, Double(samplesRead) / expected) : 0
  }

  /// Open `recording` for reading in Blocks of `blockLength` samples.
  ///
  /// - Throws: When the Recording cannot be opened as audio, or opens but holds none, as an
  ///   Ogg file does that is damaged.
  public init(recording: URL, blockLength: Int) throws {
    file = try AVAudioFile(forReading: recording)
    guard file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
    // The converter only resamples. Asked to also reduce stereo to mono it
    // keeps the left channel and silently drops the right, so the channels
    // are averaged here instead.
    guard
      let resampledFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Double(Block.sampleRate),
        channels: file.processingFormat.channelCount, interleaved: false),
      let converter = AVAudioConverter(from: file.processingFormat, to: resampledFormat),
      let converted = AVAudioPCMBuffer(
        pcmFormat: resampledFormat, frameCapacity: AVAudioFrameCount(blockLength))
    else {
      throw CocoaError(.fileReadUnknown)
    }
    self.converter = converter
    self.converted = converted
    self.blockLength = blockLength
  }

  /// Return the next Block, or `nil` once the Recording is exhausted.
  ///
  /// Every Block has the full length except the last, which holds whatever
  /// audio remained.
  public func nextBlock() throws -> Block? {
    while pending.count < blockLength, !isExhausted {
      try decodeMore()
    }
    guard !pending.isEmpty else { return nil }

    let samples = Array(pending.prefix(blockLength))
    pending.removeFirst(samples.count)
    samplesRead += samples.count
    return Block(samples: samples)
  }

  /// Convert at most one more Block's worth of audio into `pending`.
  ///
  /// The converter pulls from the file only what it needs to fill its
  /// output, which is what bounds the audio held at once.
  private func decodeMore() throws {
    var readError: (any Error)?
    var conversionError: NSError?
    let status = converter.convert(to: converted, error: &conversionError) {
      [file] frameCount, inputStatus in
      let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount)
      do {
        // Reading at the end of the file throws, so the end has to be
        // recognized before the read.
        if let input, file.framePosition < file.length {
          try file.read(into: input)
          if input.frameLength > 0 {
            inputStatus.pointee = .haveData
            return input
          }
        }
      } catch {
        if !file.isMissingOnlyItsLastPacket(after: error) { readError = error }
      }
      inputStatus.pointee = .endOfStream
      return nil
    }

    if let readError { throw readError }
    if status == .error { throw conversionError ?? CocoaError(.fileReadUnknown) }

    appendMixedDown(converted)
    if status == .endOfStream { isExhausted = true }
  }

  /// Append the average of `buffer`'s channels to `pending`, so that speech
  /// on any channel of the Recording is heard.
  private func appendMixedDown(_ buffer: AVAudioPCMBuffer) {
    let frames = Int(buffer.frameLength)
    let channels = (0..<Int(buffer.format.channelCount)).map {
      UnsafeBufferPointer(start: buffer.floatChannelData![$0], count: frames)
    }
    guard channels.count > 1 else {
      pending.append(contentsOf: channels[0])
      return
    }
    let scale = 1 / Float(channels.count)
    pending.append(
      contentsOf: (0..<frames).map { frame in
        channels.reduce(0) { $0 + $1[frame] } * scale
      })
  }
}

extension AVAudioFile {
  /// The longest that one packet of Opus can last, in seconds.
  private static let longestPacket = 0.12

  /// Whether `error`, which a read at the current position threw, only means that the audio
  /// has ended a packet sooner than `length` says.
  ///
  /// WhatsApp ends a voice message with a packet of silence that is a single byte. iOS 27
  /// counts it in the length but does not decode it, and says that the file has ended. The
  /// same error further from the end comes from a damaged file.
  fileprivate func isMissingOnlyItsLastPacket(after error: any Error) -> Bool {
    let missing = Double(length - framePosition) / processingFormat.sampleRate
    return (error as NSError).code == Int(kAudioFileEndOfFileError)
      && missing <= Self.longestPacket
  }
}
