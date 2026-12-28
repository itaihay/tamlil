import Foundation

/// How far before its start a Segment counts as heard, in seconds.
///
/// After a move to the start of a Segment, the audio may tell a time a hair before
/// it, which must not count as the Segment before. It is less than a person
/// notices, and far less than two Segments start apart.
private let earliness: TimeInterval = 0.02

/// What a person hears from a certain time on: a Segment, or a line of a Transcript.
public protocol Timed {
  /// Seconds from the start of the Recording.
  var start: TimeInterval { get }
}

extension Segment: Timed {}

extension RandomAccessCollection where Element: Timed {
  /// Return the place of the Segment that is heard at `time`, or `nil` if none has
  /// started by then, as before the first and when there are none.
  ///
  /// It is the last one that has started. So in a pause it is the one before the
  /// pause, after the last it is the last, up to the end of the Recording, and
  /// where one starts before another has ended it is the later.
  ///
  /// These are in the order they start, as a screen shows them. It is
  /// quick however many there are, since it is asked many times a second.
  public func index(heardAt time: TimeInterval) -> Index? {
    var (low, high) = (0, count)
    while low < high {
      let middle = (low + high) / 2
      if self[index(startIndex, offsetBy: middle)].start <= time + earliness {
        low = middle + 1
      } else {
        high = middle
      }
    }
    return low == 0 ? nil : index(startIndex, offsetBy: low - 1)
  }
}
