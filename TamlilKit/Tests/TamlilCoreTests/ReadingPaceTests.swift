import Foundation
import Testing

import TamlilCore

/// Specify how large a Batch a writer is given to read as it learns how fast the phone it is
/// on reads.
@Suite struct ReadingPaceTests {
  /// The room a summary model is loaded with, as the engine loads it.
  private func pace(upTo most: Int = 512) -> ReadingPace { ReadingPace(upTo: most) }

  /// Guard the first Batch, which is read before anything is known about the phone: it has to
  /// be small enough for the slowest phone to get through it well inside the half minute after
  /// which iOS ends a background task that shows no progress.
  @Test func startsSmall() {
    #expect(pace().next == 32)
  }

  /// Guard the whole point of this: a phone that got through its first Batch in a fraction of
  /// the time there is for one is given proportionally more to read next, so that a long
  /// Transcript is not read in hundreds of small Batches with their overhead paid each time.
  @Test func asksForMoreOfAPhoneThatWasQuick() {
    var pace = pace()
    pace.measure(32, took: .seconds(1))
    #expect(pace.next == 128)
  }

  /// Guard a phone that slows down, as one does when it grows warm or when iOS takes the GPU
  /// away in the middle of a Transcript: the Batches become small again, so that the one after
  /// a slow one does not outlast the background task as well.
  @Test func asksForLessOfAPhoneThatSlowedDown() {
    var pace = pace()
    pace.measure(32, took: .seconds(1))
    pace.measure(128, took: .seconds(16))
    #expect(pace.next == 32)
  }

  /// Guard both ends: a Batch is never smaller than the one it starts with, however slow the
  /// phone, and never larger than what the model was loaded to take at once, however quick.
  @Test func staysBetweenTheSmallestAndTheLargestBatch() {
    var pace = pace()
    pace.measure(32, took: .seconds(600))
    #expect(pace.next == 32)
    pace.measure(32, took: .milliseconds(1))
    #expect(pace.next == 512)
  }

  /// Guard a model loaded with room for fewer tokens than a Batch usually starts with, which
  /// must never be asked for more than it can take.
  @Test func neverAsksForMoreThanTheModelWasLoadedToTake() {
    var pace = pace(upTo: 16)
    #expect(pace.next == 16)
    pace.measure(16, took: .milliseconds(1))
    #expect(pace.next == 16)
  }

  /// Guard the last Batch of a text, which is only what is left of it: its own overhead makes
  /// a small Batch look slow, and the pace is kept for the next text, so a Transcript's last
  /// few tokens must not decide how the part after it is read.
  @Test func ignoresABatchSmallerThanItAskedFor() {
    var pace = pace()
    pace.measure(32, took: .seconds(1))
    pace.measure(3, took: .seconds(1))
    #expect(pace.next == 128)
  }

  /// Guard a Batch that took no measurable time, which divides by nothing: the pace stays
  /// where it is, since growing on no evidence is what this exists to avoid.
  @Test func keepsThePaceAfterABatchThatTookNoTime() {
    var pace = pace()
    pace.measure(32, took: .seconds(1))
    pace.measure(128, took: .zero)
    #expect(pace.next == 128)
  }
}
