import BackgroundTasks
import Foundation
import TamlilCore

/// Obtain background tasks from the system as `BGContinuedProcessingTask`s,
/// which start in the foreground and may carry on after the app is left.
///
/// There is one for the whole process, because the system kills an app that
/// registers the same identifier twice.
@MainActor
final class ContinuedProcessingScheduler: BackgroundTaskScheduler {
  static let shared = ContinuedProcessingScheduler()

  /// The identifier that `Info.plist` permits. The system requires it to
  /// start with the bundle's own.
  static let identifier = (Bundle.main.bundleIdentifier ?? "") + ".transcription"

  /// `Info.plist` does not permit the identifier.
  struct NotPermitted: Error {}

  /// Whether the system accepted the launch handler, which is registered the
  /// first time this is asked.
  private(set) lazy var isRegistered = BGTaskScheduler.shared.register(
    forTaskWithIdentifier: Self.identifier, using: .main
  ) { [weak self] task in
    guard let task = task as? BGContinuedProcessingTask else {
      task.setTaskCompleted(success: false)
      return
    }
    self?.launch?(ContinuedProcessingTask(task))
  }

  /// Who receives the task that was last requested.
  private var launch: (@MainActor (any BackgroundTask) -> Void)?

  private init() {}

  /// Ask for a task, letting it start later if the system has no room now.
  func request(launch: @escaping @MainActor (any BackgroundTask) -> Void) throws {
    guard isRegistered else { throw NotPermitted() }
    self.launch = launch
    let request = BGContinuedProcessingTaskRequest(
      identifier: Self.identifier, title: "Working on your recordings",
      subtitle: "The text will be in Tamlil.")
    request.strategy = .queue
    try BGTaskScheduler.shared.submit(request)
  }

  func withdraw() {
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
  }
}

/// Present one of the system's tasks as `TamlilCore` knows them.
@MainActor
private final class ContinuedProcessingTask: BackgroundTask {
  private let task: BGContinuedProcessingTask
  var onExpiry: (@MainActor () -> Void)?

  var progress: Progress { task.progress }

  init(_ task: BGContinuedProcessingTask) {
    self.task = task
    // The system does not promise to call this on the main thread. The cycle
    // it makes is broken by `complete(success:)`.
    task.expirationHandler = { @Sendable in
      Task { @MainActor in self.onExpiry?() }
    }
  }

  func complete(success: Bool) {
    task.expirationHandler = nil
    task.setTaskCompleted(success: success)
  }
}
