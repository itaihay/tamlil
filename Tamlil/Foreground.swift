import UIKit
import os

/// Tell whether the app is in the foreground, from any thread.
///
/// It counts as there until it has left altogether, which is when the system begins to refuse
/// it the GPU.
final class Foreground: Sendable {
  @MainActor static let shared = Foreground()

  private let state: OSAllocatedUnfairLock<Bool>

  var isIn: Bool { state.withLock { $0 } }

  @MainActor private init() {
    let state = OSAllocatedUnfairLock(
      initialState: UIApplication.shared.applicationState != .background)
    self.state = state
    for (name, isIn) in [
      (UIApplication.didEnterBackgroundNotification, false),
      (UIApplication.willEnterForegroundNotification, true),
    ] {
      // Without a queue it is called at once, before the system goes on.
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
        state.withLock { $0 = isIn }
      }
    }
  }
}
