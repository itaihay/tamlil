import Foundation

/// Hold the system's leave to go on working once the person has left the app.
@MainActor
public protocol BackgroundTask: AnyObject {
  /// What the system reads, and shows the person, as the task's progress.
  var progress: Progress { get }

  /// Called when the system ends the task before `complete(success:)`,
  /// whether for its own reasons or because the person cancelled it in the
  /// system's interface: the system does not say which.
  var onExpiry: (@MainActor () -> Void)? { get set }

  /// Tell the system that the task is over, after which the app may be
  /// suspended.
  func complete(success: Bool)
}

/// Ask the system for background tasks.
///
/// This is the seam between the rules in `ContinuedWork` and the
/// BackgroundTasks framework, which exists on the phone alone.
@MainActor
public protocol BackgroundTaskScheduler {
  /// Ask for a background task, which `launch` receives once it starts.
  ///
  /// That may be some time later, or never.
  ///
  /// - Throws: When the system refuses.
  func request(launch: @escaping @MainActor (any BackgroundTask) -> Void) throws

  /// Take back a request whose task has not started.
  func withdraw()
}

/// Keep Transcriptions, and Summaries being made, going when the person leaves the
/// app, for as long as the system allows.
///
/// What is said of a Transcription here goes for a Summary as well.
///
/// All of them share one background task. The system ends a task that reports
/// no progress, so a Transcription that is waiting its turn could not keep a
/// task of its own; sharing one, it is carried by whichever is running.
///
/// Nothing here runs a Transcription or holds one up. When the system refuses
/// the task, Transcriptions simply run while the app is open.
@MainActor
final class ContinuedWork {
  /// One Transcription's part in the shared background task.
  @MainActor
  final class Member {
    fileprivate let onInterruption: (@MainActor (Member) -> Void)?
    fileprivate var fraction = 0.0
    fileprivate var hasEnded = false
    fileprivate var hasFinished = false
    private let owner: ContinuedWork

    fileprivate init(
      of owner: ContinuedWork, onInterruption: (@MainActor (Member) -> Void)?
    ) {
      self.owner = owner
      self.onInterruption = onInterruption
    }

    /// Whether this Transcription needs the background task, rather than
    /// only adding to its progress.
    fileprivate var isContinued: Bool { onInterruption != nil }

    /// Record that `fraction` of the Recording, from 0 to 1, is processed.
    ///
    /// Reports may arrive out of order; the furthest one counts.
    func report(_ fraction: Double) {
      guard !hasEnded else { return }
      self.fraction = max(self.fraction, min(fraction, 1))
      owner.showProgress()
    }

    /// Declare the Transcription over, `finished` if it produced a
    /// Transcript. Only the first call counts.
    func end(finished: Bool) {
      guard !hasEnded else { return }
      hasEnded = true
      hasFinished = finished
      owner.memberEnded()
    }
  }

  /// Where the shared background task stands.
  private enum Stage {
    case none
    case requested
    case running(any BackgroundTask)
  }

  /// How finely each Transcription's progress is shown.
  private static let unitsPerMember: Int64 = 1_000

  private let scheduler: any BackgroundTaskScheduler
  private var stage = Stage.none

  /// Every Transcription under way, and those that ended while the current
  /// task has been needed, which stay so that its progress never falls back.
  private var members: [Member] = []

  /// Create a holder that obtains its background task from `scheduler`.
  init(scheduler: any BackgroundTaskScheduler) {
    self.scheduler = scheduler
  }

  /// Keep a Transcription that is about to start going in the background.
  ///
  /// Call it from the foreground, because the system accepts no other request.
  ///
  /// `onInterruption` is given the member back if the system ends the background
  /// task first.
  /// A Transcription that is running must then be cancelled and its member
  /// ended. One that has yet to start may stay, and is carried again once a
  /// new task is asked for.
  func add(onInterruption: @escaping @MainActor (Member) -> Void) -> Member {
    let member = Member(of: self, onInterruption: onInterruption)
    members.append(member)
    requestTaskIfNone()
    showProgress()
    return member
  }

  /// Count the progress of a Transcription that has other means of running in
  /// the background, as the **Transcribe Recording** Action does.
  ///
  /// It never asks for the background task, but its progress is what keeps
  /// that task alive while a Transcription waits for it to end.
  func follow() -> Member {
    let member = Member(of: self, onInterruption: nil)
    members.append(member)
    return member
  }

  /// Ask for the background task again if Transcriptions are left without one,
  /// because the system refused it or ended it.
  ///
  /// Call it whenever the app comes to the foreground.
  func returnedToForeground() {
    requestTaskIfNone()
  }

  /// Ask for the shared task if a Transcription needs it, unless it is running
  /// or on its way. After a refusal the next occasion asks again.
  private func requestTaskIfNone() {
    guard case .none = stage, isNeeded else { return }
    stage = .requested
    do {
      try scheduler.request { [weak self] in self?.launched($0) }
    } catch {
      stage = .none
    }
  }

  /// Take up a task that the system has started, or end it at once if
  /// nothing needs it any longer.
  private func launched(_ task: any BackgroundTask) {
    guard case .requested = stage else {
      task.complete(success: true)
      return
    }
    stage = .running(task)
    task.onExpiry = { [weak self, weak task] in
      guard let self, let task else { return }
      expired(task)
    }
    showProgress()
  }

  /// Whether any Transcription needs the background task.
  private var isNeeded: Bool { members.contains { $0.isContinued && !$0.hasEnded } }

  /// Let go of a task that the system has ended, and tell every Transcription
  /// it was keeping going.
  private func expired(_ task: any BackgroundTask) {
    guard case .running(let current) = stage, current === task else { return }
    stage = .none
    task.complete(success: false)
    members.removeAll { $0.hasEnded }
    for member in members { member.onInterruption?(member) }
  }

  /// Let go of the task once no Transcription needs it.
  private func memberEnded() {
    if isNeeded {
      showProgress()
    } else {
      releaseTask()
    }
  }

  /// Complete or withdraw the task, and forget the Transcriptions that ended.
  private func releaseTask() {
    let succeeded = members.allSatisfy { !$0.isContinued || $0.hasFinished }
    members.removeAll { $0.hasEnded }
    let released = stage
    stage = .none
    switch released {
    case .none: break
    case .requested: scheduler.withdraw()
    case .running(let task): task.complete(success: succeeded)
    }
  }

  /// Show the system how far all the Transcriptions together have got.
  ///
  /// One unit is never completed, so that the task does not read as finished
  /// while a recognizer is still turning what it heard into Segments.
  private func showProgress() {
    guard case .running(let task) = stage else { return }
    // A followed Transcription that has yet to start is behind the others in
    // the queue, so they do not wait for it.
    let counted = members.filter { $0.isContinued || $0.fraction > 0 }
    task.progress.totalUnitCount = Int64(counted.count) * Self.unitsPerMember + 1
    task.progress.completedUnitCount = counted.reduce(0) { sum, member in
      let fraction = member.hasEnded ? 1 : member.fraction
      return sum + Int64((fraction * Double(Self.unitsPerMember)).rounded())
    }
  }
}
