import Foundation

import TamlilCore

/// Stand in for the system: count what is asked of it, and start a task when
/// a test says so.
@MainActor
final class FakeScheduler: BackgroundTaskScheduler {
  struct Refusal: Error {}

  var refuses = false
  private(set) var requests = 0
  private(set) var withdrawals = 0
  private var launchHandler: (@MainActor (any BackgroundTask) -> Void)?

  func request(launch: @escaping @MainActor (any BackgroundTask) -> Void) throws {
    requests += 1
    if refuses { throw Refusal() }
    launchHandler = launch
  }

  func withdraw() {
    withdrawals += 1
  }

  /// Start the task that was last requested.
  func launch() -> FakeTask {
    let task = FakeTask()
    launchHandler?(task)
    return task
  }
}

/// Note how a background task was completed.
@MainActor
final class FakeTask: BackgroundTask {
  let progress = Progress()
  var onExpiry: (@MainActor () -> Void)?
  private(set) var completions: [Bool] = []

  func complete(success: Bool) {
    completions.append(success)
  }
}
