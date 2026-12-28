import Foundation

/// Hold the audio of one Stretch, as 16 kHz mono samples, and where in the Recording it lies.
public struct Stretch: Sendable {
  /// How long a Stretch is, in seconds, of a Recording that has more than one. The last may be
  /// half as long again.
  ///
  /// It is provisional until #44 has tried it on real meetings. On test Recordings made of
  /// scripted voices, in a minute too little is heard of some to know them again, and with three
  /// minutes there was nothing more to gain. The engine says nothing while it first looks for
  /// speech, which took it 6 seconds for the longest Stretch on a computer, and a phone may be
  /// several times slower. The system ends a background task after about 30 seconds of that.
  public static let length: TimeInterval = 120

  /// Seconds from the start of the Recording.
  let start: TimeInterval

  let samples: [Float]

  /// How much of the Recording comes before it and up to its end, from 0 to 1. It is an estimate
  /// where the file does not tell its length exactly.
  let share: ClosedRange<Double>

  /// How far Speaker Detection is when `fraction` of this Stretch is done.
  func progress(_ fraction: Double) -> Double {
    share.lowerBound + (share.upperBound - share.lowerBound) * min(max(fraction, 0), 1)
  }
}

/// Read a Recording from start to end as Stretches.
///
/// It is read Block by Block and never held as a whole. What is held is the Stretch, and about
/// half of the next one, which is how it knows whether the rest is long enough to be a Stretch.
struct StretchReader {
  private let reader: BlockReader

  /// How many samples a Stretch has at most, except the last.
  private let length: Int

  /// How many samples at the end of a Stretch are searched for a pause to end it in.
  private var searched: Int { length / 12 }

  /// The steps in which that is done, in samples: a twentieth of a second.
  private static let step = Block.sampleRate / 20

  /// What is read and not yet handed out.
  private var pending: [Float] = []

  private var isExhausted = false

  /// How many samples have been handed out.
  private var handedOut = 0

  /// How much of the Recording that was.
  private var share = 0.0

  /// Open `recording` for reading in Stretches of `length` seconds.
  ///
  /// - Throws: When the Recording cannot be opened as audio.
  init(recording: URL, length: TimeInterval) throws {
    reader = try BlockReader(recording: recording, blockLength: Block.sampleRate)
    self.length = max(Int(length * Double(Block.sampleRate)), 1)
  }

  /// Return the next Stretch, or `nil` once the Recording is exhausted.
  ///
  /// The last is from half as long as the others to half as long again, since in a short rest
  /// nobody would be heard well enough to be known again. A Recording shorter than that is one
  /// Stretch. The others end in the clearest pause of their last twelfth, so that hardly a word is
  /// cut, and nobody is heard by the scrap of a turn alone.
  ///
  /// - Throws: `CancellationError` when the task is cancelled, or when the audio cannot be read.
  mutating func nextStretch() throws -> Stretch? {
    while !isExhausted, pending.count < length + length / 2 {
      try Task.checkCancellation()
      if let block = try reader.nextBlock() {
        pending += block.samples
      } else {
        isExhausted = true
      }
    }
    guard !pending.isEmpty else { return nil }

    let start = handedOut
    let before = share
    var samples = pending
    if pending.count >= length + length / 2 {
      let end = endInAPause()
      samples = Array(pending[..<end])
      pending.removeFirst(end)
      let read = Double(handedOut + end + pending.count)
      share = max(before, reader.fractionRead * Double(handedOut + end) / read)
    } else {
      pending = []
      share = 1
    }
    handedOut += samples.count
    return Stretch(
      start: Double(start) / Double(Block.sampleRate), samples: samples, share: before...share)
  }

  /// Return how much of what is pending is the next Stretch, which has more after it: up to the
  /// middle of the quietest quarter of a second, or all of it that may be if it is equally loud.
  private func endInAPause() -> Int {
    let half = Block.sampleRate / 8
    var best = (end: length, loudness: Float.infinity)
    for end in stride(from: length, through: length - searched, by: -Self.step)
    where end >= half && end + half <= pending.count {
      let loudness = pending[end - half..<end + half].reduce(0) { $0 + $1 * $1 }
      if loudness < best.loudness { best = (end, loudness) }
    }
    return best.end
  }
}
