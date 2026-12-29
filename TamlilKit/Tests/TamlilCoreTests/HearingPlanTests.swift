import Foundation
import Testing

import TamlilCore

/// Specify which stretches a recognizer is given that hears half a minute at once.
@Suite struct HearingPlanTests {
  private func next(
    _ speech: [ClosedRange<TimeInterval>], length: TimeInterval = 30, isEnd: Bool = false
  ) -> HearingPlan {
    HearingPlan.next(speech: speech, length: length, isEnd: isEnd)
  }

  /// Guard against words that are made up where nobody speaks.
  @Test func skipsWhatHasNoSpeechInIt() {
    // The end is kept, where a word may have begun.
    #expect(next([]) == .skip(to: 29.6))
    #expect(next([], length: 12, isEnd: true) == .skip(to: 12))
    // A long silence before the first word goes first, for more to fit after it.
    #expect(next([10...29]) == .skip(to: 9.8))
    #expect(next([5...8], length: 10, isEnd: true) == .hear(4.8...8.2))
  }

  /// Guard against cutting a word in two: a stretch ends in the longest pause of its second
  /// half, or after the last word if there is a pause at the end.
  @Test func endsAStretchInAPause() {
    #expect(next([0...10, 13...20, 20.5...25, 26...30]) == .hear(0...25.5))
    #expect(next([0.5...28]) == .hear(0.3...28.2))
  }

  /// Guard speech without any pause late enough, which has to be cut somewhere.
  @Test func hearsAllOfSpeechWithoutAPause() {
    #expect(next([0...30]) == .hear(0...30))
    #expect(next([0...5, 9...30]) == .hear(0...30))
  }

  /// Guard the end of a Recording, after which there is no more to wait for.
  @Test func hearsUpToTheLastWordAtTheEnd() {
    #expect(next([0...10, 12...20], length: 20.1, isEnd: true) == .hear(0...20.1))
  }

  /// Guard against losing words that the recognizer left for the next time, and against
  /// hearing any twice.
  @Test func goesOnFromTheLastWordIfSpeechIsLeft() {
    func resumption(_ lastWord: TimeInterval?) -> TimeInterval {
      HearingPlan.resumption(after: 0...28, lastWord: lastWord, speech: [0...12, 14...28])
    }
    #expect(resumption(27.5) == 28)
    #expect(resumption(12) == 12)
    // Nothing was heard, and it would not be the next time either.
    #expect(resumption(nil) == 28)
    #expect(resumption(0.5) == 28)
  }
}
