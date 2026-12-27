import Foundation
import Observation

/// Say what became of a Recording that another app shared to Tamlil.
public enum Arrival: Equatable, Sendable {
  /// Tamlil has it, and the page of this Unsaved Recording or Entry is to be opened. That may
  /// have been there before, whatever its state, if it holds the same audio.
  case kept(UUID)

  /// The file called `name` could not be kept, and nothing is listed for it.
  case notKept(name: String)
}

/// Take in the Recordings that other apps share to Tamlil, transcribe them, and keep each with
/// its Transcript and its Summary until the person saves or dismisses it (ADR 0003).
///
/// They are kept as the Entries of the Library are, but apart from them. Everything here is
/// on disk before it is shown, except how far the work on it has got, so what is made on a
/// directory that an earlier one used carries on from where that one was closed.
///
/// Make only one at a time for a directory, as with a `Library`.
@MainActor
@Observable
public final class UnsavedRecordings<R: Recognizer & Sendable> {
  /// Every Unsaved Recording, the one that arrived last first.
  public var recordings: [UnsavedRecording] { store.records.map(\.recording) }

  /// What became of each Recording that was shared since `takeArrivals()` was last called,
  /// in order.
  ///
  /// They wait here because sharing a Recording is itself a way of launching the app, and it
  /// may arrive before there is a screen to show it.
  public private(set) var arrivals: [Arrival] = []

  private let store: RecordingStore<R, UnsavedDetails>
  @ObservationIgnored private let library: Library<R>
  @ObservationIgnored private let container: URL

  /// Open what is kept in `directory`, and carry on with what was waiting when the app was last
  /// closed, both here and in the `library`, in the order it was asked for. It has to
  /// be outside the directory of the `library`, and on the same volume.
  ///
  /// The Recordings are transcribed, summarized and played by what the `library` has for its
  /// Entries, and go into it when they are saved.
  ///
  /// `container` is the directory in which every file is Tamlil's own. The
  /// system usually delivers a shared file as a copy somewhere inside the
  /// app's container, and such a copy is Tamlil's to move and delete. A file
  /// from anywhere else is somebody's original, and is only ever read.
  public init(
    directory: URL, library: Library<R>, container: URL = URL(filePath: NSHomeDirectory())
  ) {
    self.library = library
    self.container = container
    store = library.openUnsaved(in: RecordingFiles(in: "Recordings", of: directory))
    // The app was closed before a Transcription had ended that was going on in an Entry.
    store.files.removeDisowned()
    // The app was closed between the two steps of a save, and the Entry has everything.
    for record in store.records where library.holds(record.id) { store.letGo(of: record.id) }
    store.order.joinLine()
  }

  // MARK: - Arriving

  /// Take in `recording`, which another app has just shared, with these `options`, and put it
  /// at the end of the Line. If Tamlil holds the same audio already, saved or not, that stays
  /// as it is and nothing is added.
  ///
  /// The file is brought in at once, since nobody says how long it stays where it is. It is
  /// listed, and `arrivals` tells of it, after it has been looked at, which takes a moment for
  /// a long one and is done away from the main actor.
  ///
  /// Call it from the foreground, for its Transcription to go on in the background.
  public func receive(_ recording: URL, options: TranscriptionOptions) {
    let id = UUID()
    let name = Entry.firstName(for: recording)
    let date = Date()
    let audio = try? bringIn(recording, as: id)
    library.inTurn {
      guard let audio else { return self.arrivals.append(.notKept(name: name)) }
      self.arrivals.append(
        await self.keep(audio, as: id, named: name, from: date, options: options))
    }
  }

  /// Hand over what became of every Recording that has arrived since the last call.
  public func takeArrivals() -> [Arrival] {
    defer { arrivals = [] }
    return arrivals
  }

  /// List the Recording `id`, whose `audio` was brought in, and have it transcribed, unless the
  /// same audio is there already.
  private func keep(
    _ audio: URL, as id: UUID, named name: String, from date: Date, options: TranscriptionOptions
  ) async -> Arrival {
    defer { store.files.removeIncoming(id) }
    guard let digest = try? await store.files.digest(of: audio) else {
      return .notKept(name: name)
    }
    if let holder = library.holder(of: digest) { return .kept(holder) }
    var length: TimeInterval?
    var isUnreadable = false
    do { length = try await store.files.length(of: audio) } catch { isUnreadable = true }

    let details = UnsavedDetails(
      name: name, dateAdded: date, audioDigest: digest, audioFile: audio.lastPathComponent,
      state: isUnreadable ? .failed : .waiting, turn: isUnreadable ? nil : store.order.last,
      includesTimestamps: options.includesTimestamps, length: length,
      isUnreadable: isUnreadable)
    guard (try? store.files.finish(id, with: details)) != nil else {
      return .notKept(name: name)
    }
    store.insert(RecordingStore.Record(id: id, details: details))
    store.order.joinLine()
    return .kept(id)
  }

  /// Bring `recording` to where the Recording `id` is put together, and return where it is now.
  private func bringIn(_ recording: URL, as id: UUID) throws -> URL {
    let isScoped = recording.startAccessingSecurityScopedResource()
    defer {
      if isScoped { recording.stopAccessingSecurityScopedResource() }
    }
    let isOurs = Self.contains(container, recording)
    do {
      return try store.files.bringIn(recording, as: id, moving: isOurs)
    } catch {
      // Nobody else would ever delete it.
      if isOurs { try? FileManager.default.removeItem(at: recording) }
      throw error
    }
  }

  /// Say whether `file` lies somewhere below `directory`, seeing through the
  /// symbolic links by which one place on the phone goes by two paths.
  private static func contains(_ directory: URL, _ file: URL) -> Bool {
    let outer = directory.resolvingSymlinksInPath().pathComponents
    let inner = file.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents
    return inner.starts(with: outer)
  }

  // MARK: - Saving and dismissing

  /// Make the Unsaved Recording `id` an Entry on the main page of the Library, with its audio,
  /// its Transcript and its Summary. The Entry has the same id, and if the Recording is playing
  /// it plays on.
  ///
  /// It can be saved at any point. A Transcription or a Summary that is waiting or running keeps
  /// its place in the Line and goes on in the Entry, and one that ended without a Transcript
  /// can be tried again there.
  ///
  /// It returns `nil` if there is no such Recording, perhaps because it was dismissed while
  /// this waited for another addition, or if it is not audio. It is never there already, since
  /// the same audio is held once. Unless it was added it stays as it is.
  public func save(_ id: UnsavedRecording.ID) async -> Addition? {
    await library.saveUnsaved(id)
  }

  /// Remove the Unsaved Recording `id` for good, with its audio, its Transcript and its
  /// Summary, stopping whatever is being done about it, and stopping it if it is playing.
  ///
  /// `UnsavedRecording.dismissal` says what to ask first.
  ///
  /// - Throws: When the files cannot be removed. It is then left as it was, and so is its
  ///   Transcription. If it was playing it is paused.
  public func dismiss(_ id: UnsavedRecording.ID) throws { try store.remove(id) }

  /// Save every Unsaved Recording that there is now, as `save(_:)` does, and return what the
  /// person has to be told, if some of them had to stay.
  ///
  /// The new Entries are listed in the order the Recordings were in here.
  public func saveAll() async -> NoticeReason? {
    var left: Set<UnsavedRecording.ID> = []
    var isShortOfSpace = false
    // From the oldest on, because the Entry that is added last is listed first.
    for recording in recordings.reversed() {
      guard recording.canBeSaved else {
        left.insert(recording.id)
        continue
      }
      // Without an answer it was saved or dismissed by itself while this was under way.
      if case .failed = await save(recording.id) {
        left.insert(recording.id)
        isShortOfSpace = true
      }
    }
    left.formIntersection(recordings.map(\.id))
    // Of two reasons, the one that the person can do something about.
    return left.isEmpty
      ? nil : .notAllSaved(left, isShortOfSpace ? .notSaved : .unreadableRecording)
  }

  /// What the person is asked before all of them are dismissed, or `nil` if there are none.
  public var dismissalOfAll: Dismissal? { Dismissal(ofAll: recordings) }

  /// Remove every Unsaved Recording that the person was asked about in `dismissal`, as
  /// `dismiss(_:)` does, and return what they have to be told, if some could not be removed.
  ///
  /// One that has arrived since stays, and one that is gone by now is none to remove.
  public func dismissAll(in dismissal: Dismissal) -> NoticeReason? {
    let left = dismissal.recordings.filter { (try? dismiss($0)) == nil }
    return left.isEmpty ? nil : .notAllDismissed(left)
  }
}

extension UnsavedRecordings: RecordingKeeper {
  public var canSummarize: Bool { store.writer != nil }

  public func audio(of id: UnsavedRecording.ID) -> URL? { store.audio(of: id) }

  public func transcript(of id: UnsavedRecording.ID) -> Transcript? { store.transcript(of: id) }

  /// Show the Transcript of the Unsaved Recording `id` with or without timestamps from now on,
  /// also in the Entry it may become.
  public func includeTimestamps(_ included: Bool, in id: UnsavedRecording.ID) {
    store.includeTimestamps(included, in: id)
  }

  /// Stop the Transcription of the Unsaved Recording `id`, which stays, and can be tried again.
  public func cancel(_ id: UnsavedRecording.ID) { store.cancel(id) }

  public func tryAgain(_ id: UnsavedRecording.ID) {
    guard store.record(id)?.recording.canBeTriedAgain == true else { return }
    store.tryAgain(id)
  }

  public func summary(of id: UnsavedRecording.ID) -> Summary? { store.files.summary(of: id) }

  public func summarize(_ id: UnsavedRecording.ID, description: String?) {
    store.summarize(id, description: description)
  }

  public func cancelSummary(_ id: UnsavedRecording.ID) { store.cancelSummary(id) }
}

extension RecordingStore.Record where Details == UnsavedDetails {
  var recording: UnsavedRecording {
    UnsavedRecording(
      id: id, name: details.name, dateAdded: details.dateAdded, length: details.length,
      openingLine: openingLine, state: details.state, progress: progress, liveText: liveText,
      options: details.options, hasSummary: hasSummary, summaryStage: summaryStage,
      isUnreadable: details.isUnreadable)
  }
}
