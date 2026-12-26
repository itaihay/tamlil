import Foundation
import Testing

@testable import TamlilCore

/// Specify how Transcriptions are kept going once the person leaves the app.
@MainActor
@Suite struct ContinuedTranscriptionsTests {
  private let scheduler = FakeScheduler()
  private let continued: ContinuedTranscriptions

  init() {
    continued = ContinuedTranscriptions(scheduler: scheduler)
  }

  /// Guard the ordinary run: one task is asked for, shows the Transcription's
  /// progress, and is completed when the Transcription finishes.
  @Test func holdsABackgroundTaskUntilTheTranscriptionFinishes() {
    let member = continued.add { _ in }
    #expect(scheduler.requests == 1)
    let task = scheduler.launch()

    member.report(0.5)
    #expect(abs(task.progress.fractionCompleted - 0.5) < 0.01)
    member.report(1)
    #expect(!task.progress.isFinished)
    #expect(task.completions.isEmpty)

    member.end(finished: true)
    #expect(task.completions == [true])
  }

  /// Guard a Transcription that was cancelled or failed: the system is not
  /// told that it succeeded.
  @Test func completesWithoutSuccessWhenThereIsNoTranscript() {
    let member = continued.add { _ in }
    let task = scheduler.launch()

    member.end(finished: false)

    #expect(task.completions == [false])
  }

  /// Guard progress made before the system starts the task.
  @Test func showsTheProgressMadeBeforeTheTaskStarted() {
    let member = continued.add { _ in }
    member.report(0.5)

    let task = scheduler.launch()

    #expect(abs(task.progress.fractionCompleted - 0.5) < 0.01)
  }

  /// Guard an early end, by the system or from its interface: every
  /// Transcription is interrupted, once, and the task is let go.
  @Test func interruptsEveryTranscriptionWhenTheTaskExpires() {
    let interruptions = Interruptions()
    let first = continued.add {
      interruptions.names.append("first")
      $0.end(finished: false)
    }
    _ = continued.add {
      interruptions.names.append("second")
      $0.end(finished: false)
    }
    let task = scheduler.launch()

    task.onExpiry?()
    task.onExpiry?()
    first.end(finished: false)

    #expect(interruptions.names == ["first", "second"])
    #expect(task.completions == [false])
  }

  /// Guard a Transcription that ended in time from a later interruption.
  @Test func leavesAnEndedTranscriptionAloneWhenTheTaskExpires() {
    let interruptions = Interruptions()
    let first = continued.add {
      interruptions.names.append("first")
      $0.end(finished: false)
    }
    _ = continued.add {
      interruptions.names.append("second")
      $0.end(finished: false)
    }
    let task = scheduler.launch()
    first.end(finished: true)

    task.onExpiry?()

    #expect(interruptions.names == ["second"])
  }

  /// Guard a Transcription that outlives the task because it had yet to start:
  /// it gets a new task once the app is in the foreground again.
  @Test func asksAgainOnReturnForATranscriptionThatStayed() {
    let member = continued.add { _ in }
    let expired = scheduler.launch()
    expired.onExpiry?()
    #expect(expired.completions == [false])
    #expect(scheduler.requests == 1)

    continued.returnedToForeground()
    continued.returnedToForeground()
    #expect(scheduler.requests == 2)
    let task = scheduler.launch()
    member.end(finished: true)
    #expect(task.completions == [true])

    continued.returnedToForeground()
    #expect(scheduler.requests == 2)
  }

  /// Guard a refusal: the Transcription is not disturbed, and the next one
  /// asks again.
  @Test func carriesOnWithoutATaskWhenTheSystemRefuses() {
    scheduler.refuses = true
    let interruptions = Interruptions()
    let member = continued.add {
      interruptions.names.append("waiting")
      $0.end(finished: false)
    }
    member.report(0.5)
    member.end(finished: true)
    #expect(interruptions.names.isEmpty)
    #expect(scheduler.withdrawals == 0)

    scheduler.refuses = false
    _ = continued.add { _ in }
    #expect(scheduler.requests == 2)
  }

  /// Guard Transcriptions waiting their turn: one task covers them all, until
  /// the last has ended, and its progress never falls back.
  @Test func keepsOneTaskForAllTranscriptionsUntilTheLastEnds() {
    let first = continued.add { _ in }
    let task = scheduler.launch()
    let second = continued.add { _ in }
    #expect(scheduler.requests == 1)

    first.report(1)
    let completed = task.progress.completedUnitCount
    first.end(finished: true)
    #expect(task.completions.isEmpty)
    #expect(task.progress.completedUnitCount == completed)
    #expect(abs(task.progress.fractionCompleted - 0.5) < 0.01)

    second.report(0.5)
    #expect(task.progress.completedUnitCount > completed)
    second.end(finished: true)
    #expect(task.completions == [true])
  }

  /// Guard a Transcription waiting for the Action's: the Action asks for no
  /// task, but its progress keeps the waiting one's task from looking stuck.
  @Test func showsTheProgressOfAnActionThatIsBeingWaitedFor() {
    let interruptions = Interruptions()
    let action = continued.follow()
    action.report(0.2)
    #expect(scheduler.requests == 0)

    let waiting = continued.add {
      interruptions.names.append("waiting")
      $0.end(finished: false)
    }
    let task = scheduler.launch()
    let before = task.progress.completedUnitCount
    action.report(0.8)
    #expect(task.progress.completedUnitCount > before)

    action.end(finished: true)
    #expect(task.completions.isEmpty)
    waiting.end(finished: true)
    #expect(task.completions == [true])
    #expect(interruptions.names.isEmpty)
  }

  /// Guard an Action queued behind the screen's Transcription: it neither
  /// holds the task open nor makes the Transcription look less far along.
  @Test func doesNotWaitForAnActionThatHasYetToStart() {
    let member = continued.add { _ in }
    let task = scheduler.launch()
    _ = continued.follow()

    member.report(0.9)
    #expect(task.progress.fractionCompleted > 0.85)
    member.end(finished: true)

    #expect(task.completions == [true])
  }

  /// Guard reports that arrive out of order, as those sent between threads
  /// may.
  @Test func ignoresAReportThatFallsBehind() {
    let member = continued.add { _ in }
    let task = scheduler.launch()

    member.report(0.6)
    member.report(0.3)

    #expect(task.progress.fractionCompleted > 0.55)
  }

  /// Guard a Transcription that ends before the system starts its task: the
  /// request is withdrawn, and a task that starts regardless is ended.
  @Test func letsGoOfATaskThatStartsTooLate() {
    let member = continued.add { _ in }
    member.end(finished: true)
    #expect(scheduler.withdrawals == 1)

    let task = scheduler.launch()

    #expect(task.completions == [true])
  }
}

/// Note which Transcriptions were interrupted, in order.
@MainActor
private final class Interruptions {
  var names: [String] = []
}
