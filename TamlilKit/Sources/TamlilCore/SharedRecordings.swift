import Foundation
import Observation

/// Take in the Recordings that other apps share to Tamlil, and hold each
/// until the screen has dealt with it.
///
/// A Recording can arrive before there is a screen to transcribe it, because
/// sharing one is itself a way of launching the app and the speech model
/// takes a moment to load. Arrivals are therefore kept in order until they
/// are asked for.
///
/// Every arrival is brought into a directory of Tamlil's own, so that its
/// Transcription does not depend on the sending app keeping the file. It stays
/// there while its Transcript is on screen, since the person may yet save both
/// to the Library.
///
/// Make only one of these at a time for a directory: a second would take the
/// Recordings of the first for ones left behind by an earlier run.
@MainActor
@Observable
public final class SharedRecordings {
  /// The Recordings that nobody has taken yet, in the order they arrived.
  public private(set) var arrivals: [URL] = []

  private let container: URL
  private let holding: URL

  /// How many pieces of work are reading each Recording, for those that any is.
  @ObservationIgnored private var uses: [URL: Int] = [:]

  /// The Recordings to delete as soon as nothing reads them any more.
  @ObservationIgnored private var unwanted: Set<URL> = []

  /// Create a holder that keeps Recordings under `holding`, where it deletes
  /// whatever an earlier run of the app left behind.
  ///
  /// `container` is the directory in which every file is Tamlil's own. The
  /// system usually delivers a shared file as a copy somewhere inside the
  /// app's container, and such a copy is Tamlil's to move and delete. A file
  /// from anywhere else is somebody's original, and is only ever read.
  public init(
    container: URL = URL(filePath: NSHomeDirectory()),
    holding: URL = FileManager.default.temporaryDirectory.appending(path: "SharedRecordings")
  ) {
    self.container = container
    self.holding = holding
    try? FileManager.default.removeItem(at: holding)
  }

  /// Take in `recording`, which another app has just shared.
  ///
  /// A file that cannot be brought in still counts as an arrival, under the
  /// URL it came with: its Transcription then fails, and says so, where
  /// dropping it here would leave the person with no answer at all.
  public func receive(_ recording: URL) {
    arrivals.append((try? bringIn(recording)) ?? recording)
  }

  /// Hand over every Recording that has arrived since the last call.
  ///
  /// Whoever takes a Recording passes it to `discard(_:)` when done with it.
  public func takeArrivals() -> [URL] {
    defer { arrivals = [] }
    return arrivals
  }

  /// Start `work`, which reads `recording`, and see to it that the held copy
  /// outlasts it even if the Recording is discarded meanwhile.
  public func hold<Outcome: Sendable>(
    _ recording: URL, during work: @escaping @MainActor () async -> Outcome
  ) -> Task<Outcome, Never> {
    // Counted here and not in the task, which may begin only after a discard.
    uses[recording, default: 0] += 1
    return Task {
      defer { endUse(of: recording) }
      return await work()
    }
  }

  /// Note that one piece of work has read all it needed of `recording`.
  private func endUse(of recording: URL) {
    uses[recording, default: 1] -= 1
    guard uses[recording] == 0 else { return }
    uses[recording] = nil
    if unwanted.remove(recording) != nil { discard(recording) }
  }

  /// Delete the held copy of `recording`, now that the screen is done with it,
  /// or as soon as any work started with `hold(_:during:)` is too.
  ///
  /// Any file that is not such a copy is left alone, so this is safe to call
  /// for a Recording that came from the files picker.
  public func discard(_ recording: URL) {
    guard Self.contains(holding, recording) else { return }
    guard uses[recording] == nil else {
      unwanted.insert(recording)
      return
    }
    try? FileManager.default.removeItem(at: recording.deletingLastPathComponent())
  }

  /// Bring `recording` into a directory of its own under `holding`, and
  /// return where it is now.
  ///
  /// The directory is what lets the file keep its name, which the screen
  /// shows, whatever else is being held.
  private func bringIn(_ recording: URL) throws -> URL {
    let isScoped = recording.startAccessingSecurityScopedResource()
    defer {
      if isScoped { recording.stopAccessingSecurityScopedResource() }
    }

    let directory = holding.appending(path: UUID().uuidString)
    let held = directory.appending(path: recording.lastPathComponent)
    let files = FileManager.default
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    do {
      if Self.contains(container, recording) {
        try files.moveItem(at: recording, to: held)
      } else {
        try files.copyItem(at: recording, to: held)
      }
    } catch {
      try? files.removeItem(at: directory)
      throw error
    }
    return held
  }

  /// Say whether `file` lies somewhere below `directory`, seeing through the
  /// symbolic links by which one place on the phone goes by two paths.
  private static func contains(_ directory: URL, _ file: URL) -> Bool {
    let outer = directory.resolvingSymlinksInPath().pathComponents
    let inner = file.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents
    return inner.starts(with: outer)
  }
}
