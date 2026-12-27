import AVFoundation
import TamlilCore

/// Take the phone's audio and give it back without blocking the screen.
@MainActor
final class SystemAudioSession: AudioSession {
  var whenLost: (@MainActor () -> Void)?

  private let session = AVAudioSession.sharedInstance()

  init() {
    observe(AVAudioSession.didBecomeInactiveNotification) { notification in
      let context =
        notification.userInfo?[AVAudioSession.deactivationContextKey]
        as? AVAudioSession.DeactivationContext
      return context?.source == .system
    }
    // Nothing that was set before this is still in force.
    observe(AVAudioSession.mediaServicesWereResetNotification) { _ in true }
  }

  func activate(_ answer: @escaping @MainActor (Bool) -> Void) {
    do {
      // This category is what is heard with the phone on silent.
      try session.setCategory(.playback)
    } catch {
      return answer(false)
    }
    // Refused, for example, during a phone call.
    session.activate(options: []) { @Sendable isActive, _ in
      Task { @MainActor in answer(isActive) }
    }
  }

  func deactivate(_ done: @escaping @MainActor () -> Void) {
    session.deactivate(options: .notifyOthersOnDeactivation) { @Sendable _, _ in
      Task { @MainActor in done() }
    }
  }

  /// Tell that the audio was lost with each notification `name` of which `isLoss`
  /// says so. This goes on for as long as the app runs, as the player does.
  private func observe(
    _ name: Notification.Name, _ isLoss: @escaping @Sendable (Notification) -> Bool
  ) {
    NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
      [weak self] notification in
      guard isLoss(notification) else { return }
      MainActor.assumeIsolated { self?.whenLost?() }
    }
  }
}
