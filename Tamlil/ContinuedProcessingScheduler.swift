import BackgroundTasks
import Foundation
import TamlilCore

/// Obtain background tasks from the system as `BGContinuedProcessingTask`s,
/// which start in the foreground and may carry on after the app is left.
///
/// There is one of each kind for the whole process, because the system kills an app
/// that registers the same identifier twice.
@MainActor
final class ContinuedProcessingScheduler: BackgroundTaskScheduler {
  /// For Transcriptions, and for Summaries being made.
  static let line = ContinuedProcessingScheduler(
    "transcription", title: "Working on your recordings", subtitle: "The text will be in Tamlil.")

  /// For the download of the summary model.
  static let download = ContinuedProcessingScheduler(
    "download", title: "Downloading the summary model", subtitle: "Tamlil uses Wi-Fi only.")

  /// For the download of the larger speech model. It is apart from the other, since both may
  /// be on their way at once.
  static let speechDownload = ContinuedProcessingScheduler(
    "speech-download", title: "Downloading the speech model",
    subtitle: "Tamlil uses Wi-Fi only.")

  /// The identifier, which `Info.plist` has to permit. The system requires it to
  /// start with the bundle's own.
  let identifier: String

  /// What the system shows the person beside the progress.
  private let title: String
  private let subtitle: String

  /// Whether the system accepted the launch handler, which is registered the
  /// first time this is asked.
  private(set) lazy var isRegistered = BGTaskScheduler.shared.register(
    forTaskWithIdentifier: identifier, using: .main
  ) { [weak self] task in
    guard let task = task as? BGContinuedProcessingTask else {
      task.setTaskCompleted(success: false)
      return
    }
    self?.launch?(ContinuedProcessingTask(task))
  }

  /// Who receives the task that was last requested.
  private var launch: (@MainActor (any BackgroundTask) -> Void)?

  private init(_ name: String, title: String, subtitle: String) {
    identifier = (Bundle.main.bundleIdentifier ?? "") + "." + name
    self.title = title
    self.subtitle = subtitle
  }

  /// Ask for a task, letting it start later if the system has no room now.
  ///
  /// Apple's documentation says not to submit from the main thread, but an
  /// Apple engineer says that it is supported and that the note is likely
  /// wrong: https://developer.apple.com/forums/thread/840876
  func request(
    launch: @escaping @MainActor (any BackgroundTask) -> Void,
    refusal: @escaping @MainActor () -> Void
  ) {
    // `Info.plist` does not permit the identifier.
    guard isRegistered else { return refusal() }
    self.launch = launch
    let request = BGContinuedProcessingTaskRequest(
      identifier: identifier, title: title, subtitle: subtitle)
    request.strategy = .queue
    // The system may answer on any queue, and long after this returns.
    BGTaskScheduler.shared.submitTaskRequest(request) { @Sendable error in
      guard error != nil else { return }
      Task { @MainActor in refusal() }
    }
  }

  func withdraw() {
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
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
