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
/// to the Library. It is played from there too, and one that was saved goes on
/// from the audio of its Entry once its screen is closed.
///
/// Make only one of these at a time for a directory: a second would take the
/// Recordings of the first for ones left behind by an earlier run.
@MainActor
@Observable
public final class SharedRecordings {
  /// The Recordings that nobody has taken yet, in the order they arrived.
  public private(set) var arrivals: [URL] = []

  /// What came of saving a Recording to the Library.
  private enum Save {
    case underway
    /// It has this Entry now, whose audio is in this file.
    case made(Entry.ID, audio: URL)
  }

  private let container: URL
  private let holding: URL
  @ObservationIgnored private let player: Player?

  /// How many pieces of work are reading each Recording, for those that any is.
  @ObservationIgnored private var uses: [URL: Int] = [:]

  /// The Recordings to delete as soon as nothing reads them any more.
  @ObservationIgnored private var unwanted: Set<URL> = []

  /// The Recordings being saved to the Library, and those that were.
  @ObservationIgnored private var saves: [URL: Save] = [:]

  /// The Summary of each Recording that one was asked after, until it is discarded.
  @ObservationIgnored private var summaries: [URL: UnsavedSummary] = [:]

  /// Create a holder that keeps Recordings under `holding`, where it deletes
  /// whatever an earlier run of the app left behind.
  ///
  /// `container` is the directory in which every file is Tamlil's own. The
  /// system usually delivers a shared file as a copy somewhere inside the
  /// app's container, and such a copy is Tamlil's to move and delete. A file
  /// from anywhere else is somebody's original, and is only ever read.
  ///
  /// `player` is what the Recordings are played by.
  public init(
    container: URL = URL(filePath: NSHomeDirectory()),
    holding: URL = FileManager.default.temporaryDirectory.appending(path: "SharedRecordings"),
    player: Player? = nil
  ) {
    self.container = container
    self.holding = holding
    self.player = player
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

  /// Save `recording` with its `transcript`, and its Summary if it has one or one is being
  /// made, to `library`, as its own `save` does, which goes on even if the Recording is
  /// discarded meanwhile.
  public func save<R>(
    _ recording: URL, with transcript: Transcript, options: TranscriptionOptions,
    to library: Library<R>
  ) -> Task<Addition, Never> {
    saves[recording] = .underway
    return hold(recording) {
      let addition = await library.save(
        recording, with: transcript, summary: self.summaries[recording], options: options)
      // An Entry that was there before is no reason to play on: the person did not
      // keep this Recording, and that Entry has a place of its own.
      if case .added(let entry) = addition, let audio = library.audio(of: entry.id) {
        self.saves[recording] = .made(entry.id, audio: audio)
      } else {
        self.saves[recording] = nil
      }
      if self.unwanted.contains(recording) { self.leaveToEntry(recording) }
      return addition
    }
  }

  /// Return what makes and holds the Summary of `recording` while it is not saved, from its
  /// `transcript` and with the writer of `library`, or `nil` if there is no speech to
  /// summarize or nothing to write it with.
  ///
  /// It is the same one each time until the Recording is discarded, so a screen that comes
  /// back to the Recording finds its Summary, or how far that is.
  public func summary<R>(
    of recording: URL, with transcript: Transcript, by library: Library<R>
  ) -> UnsavedSummary? {
    if let summary = summaries[recording] { return summary }
    let summary = library.unsavedSummary(of: transcript)
    summaries[recording] = summary
    return summary
  }

  /// Have the player go on from the audio of the Entry made of `recording`, or
  /// stop if there is none.
  ///
  /// While it is still being saved nothing changes, since the held copy stays
  /// until that is over.
  private func leaveToEntry(_ recording: URL) {
    switch saves[recording] {
    case .underway: return
    case .made(let entry, let audio):
      player?.handOver(.shared(recording), to: .entry(entry), in: audio)
    case nil: player?.forget(.shared(recording))
    }
    saves[recording] = nil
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
  /// If it is playing it stops first or, if it was saved, goes on from its
  /// Entry's audio at the same place.
  ///
  /// Its Summary is gone with it, and stops being made, unless it was saved: then the
  /// Summary is its Entry's.
  ///
  /// Any file that is not such a copy is left alone, so this is safe to call
  /// for a Recording that came from the files picker.
  public func discard(_ recording: URL) {
    leaveToEntry(recording)
    // A save that is not over may yet put it in an Entry.
    if saves[recording] == nil { summaries.removeValue(forKey: recording)?.cancel() }
    guard uses[recording] == nil else {
      unwanted.insert(recording)
      return
    }
    guard Self.contains(holding, recording) else { return }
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
