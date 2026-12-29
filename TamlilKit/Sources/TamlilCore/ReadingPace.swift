import Foundation

/// Decide how large a **Batch** a summary model is given to read at one time.
///
/// Reading a text in small Batches pays the overhead of a Batch over and over, and reading it
/// in large ones risks a single Batch taking longer than iOS allows a background task that
/// shows no progress in between. How long a Batch takes depends on the phone, the model and
/// whether the GPU was taken away, none of which is known beforehand, so this begins with a
/// Batch small enough for the slowest of them and asks for more of a phone that proves
/// quicker.
public struct ReadingPace: Sendable {
  /// The Batch to begin with, which the slowest phone was found to get through in time (#102).
  private static let smallest = 32

  /// How long one Batch should take.
  ///
  /// No phone has been measured, so this is not read off one. It is a fraction of the half
  /// minute after which iOS ends a background task that shows no progress, leaving a phone
  /// that suddenly reads several times slower room to finish the Batch it is on.
  private static let target = Duration.seconds(4)

  /// How many of the text's tokens to read next.
  public private(set) var next: Int

  /// The largest Batch to ask for, which is what the model was loaded to take at once.
  private let most: Int

  /// Pace the reading of a model that takes `most` tokens at once.
  public init(upTo most: Int) {
    self.most = most
    next = min(Self.smallest, most)
  }

  /// Take in that `tokens` were read in `elapsed`, and choose how many to read next.
  ///
  /// A Batch smaller than the one asked for says nothing about the phone: it is the remainder
  /// at the end of a text, and the overhead of a Batch makes a small one look slow. Neither
  /// does one that took no measurable time, after which the pace is left where it is rather
  /// than guessed upwards.
  public mutating func measure(_ tokens: Int, took elapsed: Duration) {
    let seconds = Self.seconds(of: elapsed)
    guard tokens >= next, seconds > 0 else { return }
    let wanted = Double(tokens) * Self.seconds(of: Self.target) / seconds
    next = min(max(Int(wanted), min(Self.smallest, most)), most)
  }

  /// Return `duration` as a number of seconds, which `Duration` gives only in parts.
  private static func seconds(of duration: Duration) -> Double {
    Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
  }
}
