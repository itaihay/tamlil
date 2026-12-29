import Foundation
import Testing

import TamlilCore

/// Stand in for the system's audio: note what is heard, and let time pass only
/// when a test says so.
///
/// It plays each file from where it is told to, for as long as `lengths` says
/// that file is, and reports to whoever opened it as the real one does.
@MainActor
final class FakeAudio: AudioOutput {
  /// One file that was opened, with what is needed to report about it, even after
  /// it was closed.
  struct Opening {
    let file: URL
    let report: @MainActor (AudioReport) -> Void
  }

  /// How long each file is, in seconds. One that is not here cannot be played.
  var lengths: [URL: TimeInterval] = [:]

  /// How long every file is that `lengths` leaves out, if they can be played.
  var usualLength: TimeInterval?

  /// Every file that was opened, in order.
  private(set) var openings: [Opening] = []

  /// The file that is open, if any.
  private(set) var file: URL?

  /// How fast the open file is being heard, or `nil` in silence.
  private(set) var speed: Double?

  /// Where in the open file the sound is, in seconds.
  private(set) var time: TimeInterval = 0

  /// Where the open file is to stop, if that is before its end.
  private var end: TimeInterval?

  /// How long the open file is, once it was found to be playable.
  private var length: TimeInterval = 0

  /// The file that is heard, or `nil` in silence.
  var heard: URL? { speed == nil ? nil : file }

  func open(
    _ file: URL, at time: TimeInterval, until end: TimeInterval?,
    report: @escaping @MainActor (AudioReport) -> Void
  ) {
    self.file = file
    self.time = time
    self.end = end
    speed = nil
    openings.append(Opening(file: file, report: report))
    guard let length = lengths[file] ?? usualLength else { return }
    self.length = length
    report(.length(length))
  }

  func play(at speed: Double) {
    guard let file, let latest = openings.last else { return }
    guard lengths[file] ?? usualLength != nil else { return latest.report(.failed) }
    self.speed = speed
  }

  func pause() { speed = nil }

  func move(to time: TimeInterval) { self.time = time }

  func close() {
    file = nil
    speed = nil
  }

  func length(of file: URL) async -> TimeInterval? { lengths[file] ?? usualLength }

  /// Let `seconds` pass for the person listening, who hears more or less of the
  /// Recording in them by its speed.
  func pass(_ seconds: TimeInterval) {
    guard let speed, let latest = openings.last else { return }
    let end = min(end ?? length, length)
    time = min(time + seconds * speed, end)
    latest.report(.time(time))
    guard time == end else { return }
    self.speed = nil
    latest.report(.ended)
  }

  /// Report about the open file, as when something outside Tamlil happens to it.
  func report(_ report: AudioReport) { openings.last?.report(report) }
}

/// Stand in for the system, which grants its audio at once unless a test has it
/// answer later.
@MainActor
final class FakeAudioSession: AudioSession {
  enum Request { case activate, deactivate }

  var whenLost: (@MainActor () -> Void)?

  /// Whether each request waits for `answer`.
  var answersLater = false

  /// Whether the system refuses its audio, as during a phone call.
  var isRefusing = false

  /// Everything that was asked for, in order.
  private(set) var requests: [Request] = []

  /// Whether Tamlil has the audio, and other apps are silent.
  private(set) var isActive = false

  private var pending: (@MainActor () -> Void)?

  func activate(_ answer: @escaping @MainActor (Bool) -> Void) {
    take(.activate) { [self] in
      isActive = !isRefusing
      answer(isActive)
    }
  }

  func deactivate(_ done: @escaping @MainActor () -> Void) {
    take(.deactivate) { [self] in
      isActive = false
      done()
    }
  }

  /// Answer the request that is waiting. One made on hearing the answer waits in
  /// its turn.
  func answer() {
    guard let pending else {
      Issue.record("Nothing was asked for")
      return
    }
    self.pending = nil
    pending()
  }

  /// Take the audio away, as for a phone call.
  func interrupt() {
    isActive = false
    whenLost?()
  }

  private func take(_ request: Request, _ answer: @escaping @MainActor () -> Void) {
    if pending != nil { Issue.record("Asked again before the system answered") }
    requests.append(request)
    if answersLater { pending = answer } else { answer() }
  }
}

/// Make a place for settings that nothing was saved in yet.
func freshSettings() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }
