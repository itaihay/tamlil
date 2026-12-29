import Foundation

/// Say what a recognizer that hears up to half a minute at once does next with the audio it
/// has gathered.
///
/// Such a recognizer makes up words where nobody speaks, and garbles those that are cut in
/// two. So it is only given audio with speech in it, which ends in a pause if there is one.
///
/// All times are in seconds from the start of what was gathered.
public enum HearingPlan: Equatable, Sendable {
  /// Let go of the audio before this time, in which nobody speaks, and gather more.
  case skip(to: TimeInterval)

  /// Recognize what is said in this stretch.
  case hear(ClosedRange<TimeInterval>)

  /// How much a recognizer can hear at once.
  public static let longest: TimeInterval = 30

  /// How much is kept around speech, whose first and last sounds are easily missed.
  private static let margin: TimeInterval = 0.2

  /// Decide about `length` seconds of audio, of which there are `longest` unless the
  /// Recording ends there. `speech` is where somebody speaks in it, in order.
  public static func next(
    speech: [ClosedRange<TimeInterval>], length: TimeInterval, isEnd: Bool
  ) -> HearingPlan {
    guard let first = speech.first, let last = speech.last else {
      // Speech that has just begun may not be noticed yet.
      return .skip(to: isEnd ? length : max(length - 2 * margin, 0))
    }
    let start = max(first.lowerBound - margin, 0)
    if start > 1, !isEnd { return .skip(to: start) }

    let end = min(last.upperBound + margin, length)
    // Somebody is still speaking where it ends, so it ends at the longest pause before, unless
    // that would leave less than half.
    if !isEnd, end == length {
      let pauses = zip(speech, speech.dropFirst())
        .map { (start: $0.upperBound, end: $1.lowerBound) }
        .filter { $0.start > length / 2 }
      if let pause = pauses.max(by: { $0.end - $0.start < $1.end - $1.start }) {
        return .hear(start...(pause.start + pause.end) / 2)
      }
    }
    return .hear(start...end)
  }

  /// Return from where to go on after `stretch` was heard, in which the last words ended at
  /// `lastWord`, or `nil` if there were none.
  ///
  /// That is its end, unless there is more `speech` after the last words, which a recognizer
  /// may leave for the next time.
  public static func resumption(
    after stretch: ClosedRange<TimeInterval>, lastWord: TimeInterval?,
    speech: [ClosedRange<TimeInterval>]
  ) -> TimeInterval {
    guard let lastWord, lastWord > stretch.lowerBound + 1, lastWord < stretch.upperBound else {
      return stretch.upperBound
    }
    let left = speech.reduce(0) { sum, span in
      sum + max(
        0, min(span.upperBound, stretch.upperBound) - max(span.lowerBound, lastWord))
    }
    return left > 1 ? lastWord : stretch.upperBound
  }
}
