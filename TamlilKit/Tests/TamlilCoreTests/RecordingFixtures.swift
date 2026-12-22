import AVFoundation
import Foundation

/// Write a WAV Recording for a test and return where it is.
///
/// `channels` holds one array of samples per channel, all of one length. The
/// file stores 32-bit floats, so what a test writes is what a reader decodes.
func writeRecording(channels: [[Float]], sampleRate: Double) throws -> URL {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString)
    .appendingPathExtension("wav")
  let settings: [String: Any] = [
    AVFormatIDKey: kAudioFormatLinearPCM,
    AVSampleRateKey: sampleRate,
    AVNumberOfChannelsKey: channels.count,
    AVLinearPCMBitDepthKey: 32,
    AVLinearPCMIsFloatKey: true,
  ]
  let file = try AVAudioFile(forWriting: url, settings: settings)
  let frames = AVAudioFrameCount(channels[0].count)
  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
  buffer.frameLength = frames
  for (index, samples) in channels.enumerated() {
    samples.withUnsafeBufferPointer { source in
      buffer.floatChannelData![index].update(from: source.baseAddress!, count: samples.count)
    }
  }
  try file.write(from: buffer)
  return url
}

/// Sample a sine tone of the given frequency, peaking at half of full scale.
func tone(frequency: Double, seconds: Double, sampleRate: Double) -> [Float] {
  (0..<Int(seconds * sampleRate)).map { index in
    0.5 * Float(sin(2 * Double.pi * frequency * Double(index) / sampleRate))
  }
}
