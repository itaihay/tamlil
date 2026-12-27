import Foundation

import TamlilCore

/// Stand in for the system: count what is asked of it, and start a task or
/// refuse a request when a test says so.
@MainActor
final class FakeScheduler: BackgroundTaskScheduler {
  /// Whether each request is refused at once.
  var refuses = false

  /// Whether each task starts as soon as it is requested.
  var launchesAtOnce = false
  private(set) var launched: [FakeTask] = []
  private(set) var requests = 0
  private(set) var withdrawals = 0
  private var launchHandler: (@MainActor (any BackgroundTask) -> Void)?
  private var refusalHandlers: [@MainActor () -> Void] = []

  func request(
    launch: @escaping @MainActor (any BackgroundTask) -> Void,
    refusal: @escaping @MainActor () -> Void
  ) {
    requests += 1
    refusalHandlers.append(refusal)
    if refuses {
      refusal()
    } else {
      launchHandler = launch
      if launchesAtOnce { _ = self.launch() }
    }
  }

  func withdraw() {
    withdrawals += 1
  }

  /// Refuse a request some time after it was made, the first being number 1.
  func refuse(request number: Int) {
    refusalHandlers[number - 1]()
  }

  /// Start the task that was last requested.
  func launch() -> FakeTask {
    let task = FakeTask()
    launched.append(task)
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
