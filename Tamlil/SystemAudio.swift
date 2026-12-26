import AVFoundation
import TamlilCore

/// Play files through the phone's speaker or headphones with `AVPlayer`, which
/// reads each from storage as it goes, however long it is.
@MainActor
final class SystemAudio: AudioOutput {
  private var opened: OpenedFile?

  /// The file whose length was last asked for or that was last opened. It is kept
  /// so that an mp3, which has to be read through before its times are exact, is
  /// not read twice when the person opens a Recording and then plays it.
  private var asset: AVURLAsset?

  /// Whether other apps have been told to be silent.
  private var isSessionActive = false

  func open(
    _ file: URL, at time: TimeInterval, report: @escaping @MainActor (AudioReport) -> Void
  ) {
    opened?.close()
    opened = OpenedFile(asset(of: file), at: time, report: report)
  }

  func play(at speed: Double) {
    guard let opened else { return }
    do {
      // Only now, because until then another app may be playing something.
      let session = AVAudioSession.sharedInstance()
      // This category is what is heard with the phone on silent.
      try session.setCategory(.playback)
      try session.setActive(true)
      isSessionActive = true
    } catch {
      // As during a phone call.
      opened.report(.failed)
      return
    }
    opened.play(at: Float(speed))
  }

  func pause() { opened?.pause() }

  func move(to time: TimeInterval) { opened?.move(to: time) }

  func close() {
    opened?.close()
    opened = nil
    asset = nil
    guard isSessionActive else { return }
    isSessionActive = false
    try? AVAudioSession.sharedInstance().setActive(
      false, options: .notifyOthersOnDeactivation)
  }

  func length(of file: URL) async -> TimeInterval? {
    guard let length = try? await asset(of: file).load(.duration), length.isNumeric
    else { return nil }
    return length.seconds
  }

  private func asset(of file: URL) -> AVURLAsset {
    if let asset, asset.url == file { return asset }
    // Exact, because the times of a Transcript are, and in an mp3 of varying bit
    // rate the times would otherwise be estimates.
    let asset = AVURLAsset(
      url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    self.asset = asset
    return asset
  }
}

/// One file that is open, with an `AVPlayer` of its own, so that nothing the
/// system still has to say of an earlier file is taken for news of this one.
@MainActor
private final class OpenedFile {
  /// How often the time is reported while playing, in seconds.
  private static let reportInterval = 0.1

  let report: @MainActor (AudioReport) -> Void

  private let item: AVPlayerItem
  private let player: AVPlayer

  /// Where to begin once the file is ready, before which it cannot be moved in.
  private var start: TimeInterval

  /// The speed at which it is to be heard, or `nil` while it is paused.
  private var speed: Float?

  private var isReady = false

  /// How many moves are still being carried out. Until they are, the times the
  /// system tells may be from before them, and nothing is to be heard of a file
  /// that has yet to get to where it begins.
  private var movesUnderway = 0

  private var status: NSKeyValueObservation?
  private var clock: Any?
  private var notifications: [any NSObjectProtocol] = []

  init(
    _ asset: AVURLAsset, at start: TimeInterval,
    report: @escaping @MainActor (AudioReport) -> Void
  ) {
    self.start = start
    self.report = report
    item = AVPlayerItem(asset: asset)
    // Made for speech. The usual one is made for music.
    item.audioTimePitchAlgorithm = .timeDomain
    player = AVPlayer(playerItem: item)
    observe()
  }

  func play(at speed: Float) {
    self.speed = speed
    playIfReady()
  }

  func pause() {
    speed = nil
    player.pause()
  }

  func move(to time: TimeInterval) {
    guard isReady else {
      start = time
      return
    }
    movesUnderway += 1
    player.seek(
      to: CMTime(seconds: time, preferredTimescale: 44_100), toleranceBefore: .zero,
      toleranceAfter: .zero
    ) { @Sendable [weak self] _ in
      guard let self else { return }
      Task { @MainActor in self.moveEnded() }
    }
  }

  /// Fall silent and stop reporting. The system requires the observers to be
  /// taken back before the player goes.
  func close() {
    pause()
    status?.invalidate()
    if let clock { player.removeTimeObserver(clock) }
    clock = nil
    for notification in notifications { NotificationCenter.default.removeObserver(notification) }
    notifications = []
    player.replaceCurrentItem(with: nil)
  }

  private func moveEnded() {
    movesUnderway -= 1
    playIfReady()
  }

  /// Play if that was asked for and nothing has to happen first.
  private func playIfReady() {
    guard let speed, isReady, movesUnderway == 0 else { return }
    player.defaultRate = speed
    player.play()
  }

  // MARK: - What the system tells

  private func observe() {
    status = item.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] _, _ in
      guard let self else { return }
      Task { @MainActor in self.statusChanged() }
    }
    clock = player.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: Self.reportInterval, preferredTimescale: 600), queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.reportTime() }
    }
    notice(AVPlayerItem.didPlayToEndTimeNotification, of: item) { _ in .ended }
    notice(AVPlayerItem.failedToPlayToEndTimeNotification, of: item) { _ in .failed }
    let reasonKey = AVPlayer.rateDidChangeReasonKey
    // The system stopped it by itself, or would not start it.
    let unasked = [
      AVPlayer.RateDidChangeReason.audioSessionInterrupted.rawValue,
      AVPlayer.RateDidChangeReason.setRateFailed.rawValue,
    ]
    notice(AVPlayer.rateDidChangeNotification, of: player) { notification in
      guard let reason = notification.userInfo?[reasonKey] as? String else { return nil }
      return unasked.contains(reason) ? .interrupted : nil
    }
    notice(AVAudioSession.interruptionNotification) { notification in
      let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      return type == AVAudioSession.InterruptionType.began.rawValue ? .interrupted : nil
    }
    notice(AVAudioSession.routeChangeNotification) { notification in
      // Headphones that are gone, after which it would play aloud.
      let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
      return reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        ? .interrupted : nil
    }
    // Every player made before this is of no more use.
    notice(AVAudioSession.mediaServicesWereResetNotification) { _ in .failed }
  }

  /// Report what `meaning` makes of each notification `name` that `object` posts,
  /// or that anything does without one.
  private func notice(
    _ name: Notification.Name, of object: AnyObject? = nil,
    _ meaning: @escaping @Sendable (Notification) -> AudioReport?
  ) {
    let observer = NotificationCenter.default.addObserver(
      forName: name, object: object, queue: .main
    ) { [weak self] notification in
      guard let report = meaning(notification) else { return }
      MainActor.assumeIsolated { self?.pass(on: report) }
    }
    notifications.append(observer)
  }

  /// Report how playing ended or was stopped, unless the person has moved away
  /// from the end meanwhile.
  private func pass(on report: AudioReport) {
    if report == .ended {
      guard movesUnderway == 0 else { return }
      speed = nil
    }
    self.report(report)
  }

  private func statusChanged() {
    switch item.status {
    case .readyToPlay:
      guard !isReady else { return }
      isReady = true
      if item.duration.isNumeric { report(.length(item.duration.seconds)) }
      if start > 0 { move(to: start) }
      playIfReady()
    case .failed: report(.failed)
    default: break
    }
  }

  private func reportTime() {
    guard isReady, speed != nil, movesUnderway == 0 else { return }
    let time = player.currentTime()
    if time.isNumeric { report(.time(time.seconds)) }
  }
}
