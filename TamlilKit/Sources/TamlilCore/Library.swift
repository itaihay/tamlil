import Foundation
import Observation

/// Keep the Recordings a person adds, transcribe them one after another, and
/// hold on to their Transcripts.
///
/// Everything a screen shows of an Entry comes from here, and everything here
/// is on disk before it is shown, except how far the running Transcription
/// has got and the text it has recognized so far. A Library made on a
/// directory that an earlier one used therefore carries on from where that one
/// was closed.
///
/// Make only one Library at a time for a directory: a second would take the
/// Entry the first is transcribing for one that was interrupted.
@MainActor
@Observable
public final class Library<R: Recognizer & Sendable> {
  /// One Entry as the Library holds it: what is on disk, and how far its
  /// Transcription has got.
  private struct Record {
    let id: UUID
    var details: EntryDetails
    var progress = 0.0
    var liveText = LiveText()

    var entry: Entry {
      Entry(
        id: id, name: details.name, dateAdded: details.dateAdded, state: details.state,
        progress: progress, liveText: liveText)
    }
  }

  /// Every Entry, the most recently added first.
  public var entries: [Entry] { records.map(\.entry) }

  /// Whether any Entry is waiting or being transcribed.
  public var isUnderway: Bool { records.contains { $0.entry.isUnderway } }

  /// The Entries, kept in the order of `entries`.
  private var records: [Record]

  @ObservationIgnored private let folder: LibraryFolder
  @ObservationIgnored private let model: ModelID
  @ObservationIgnored private let transcriber: @MainActor () async throws -> Transcriber<R>

  /// The task that works through the queue, while there is one to work through.
  @ObservationIgnored private var worker: Task<Void, Never>?

  /// The Transcription that is running, until it ends or is cancelled.
  @ObservationIgnored private var running: (id: UUID, task: Task<Transcript, any Error>)?

  /// The addition asked for last, which the next one waits for.
  @ObservationIgnored private var lastAddition: Task<Addition, Never>?

  /// Open the Library kept in `directory`, and carry on with the Entries that
  /// were waiting when it was last closed.
  ///
  /// `transcriber` is asked for the transcriber when there is something to
  /// transcribe, and may take its time, since it stands for loading the speech
  /// model: Entries wait until it answers, and stay waiting if it throws.
  /// `model` identifies the model behind it, for the Transcripts it makes.
  public init(
    directory: URL, model: ModelID,
    transcriber: @escaping @MainActor () async throws -> Transcriber<R>
  ) {
    self.folder = LibraryFolder(directory: directory)
    self.model = model
    self.transcriber = transcriber

    folder.removeLeftovers()
    records = folder.readAll().map { Record(id: $0.id, details: $0.details) }
    records.sort(by: Self.isNewer)

    // Whatever stopped the app may have been the Recording itself, so these
    // are left for the person to try again and not taken up at every launch.
    for record in records where record.details.state == .transcribing {
      move(record.id, to: .interrupted)
    }
    workThroughQueue()
  }

  /// Save a copy of `recording` as a new Entry and put it at the end of the
  /// queue, unless the Library already holds the same audio.
  ///
  /// It returns once the copy is made, without waiting for the Transcription.
  /// The file may be one the person picked from outside the app's sandbox.
  public func add(_ recording: URL) async -> Addition {
    // One at a time, or the same file added twice in quick succession would
    // find no Entry of its own either time.
    let previous = lastAddition
    let addition = Task {
      _ = await previous?.value
      return await save(recording)
    }
    lastAddition = addition
    return await addition.value
  }

  /// Stop the Transcription of the Entry `id`, or skip its turn if it is still
  /// waiting. Any other Entry is left as it is.
  public func cancel(_ id: Entry.ID) {
    guard let record = record(id), record.entry.isUnderway else { return }
    if let running, running.id == id {
      running.task.cancel()
      self.running = nil
    }
    move(id, to: .cancelled)
  }

  /// Transcribe the Entry `id` again from its saved audio, next in turn, if its
  /// Transcription ended without a Transcript.
  public func tryAgain(_ id: Entry.ID) {
    guard let record = record(id), record.entry.canBeTriedAgain else { return }
    move(id, to: .waiting, turn: (turns.min() ?? 0) - 1)
    workThroughQueue()
  }

  /// Read the Transcript of the Entry `id`, or return `nil` if it has none that
  /// can be read.
  public func transcript(of id: Entry.ID) -> Transcript? {
    folder.transcript(of: id, preferring: model)
  }

  // MARK: - Adding

  /// Carry out one addition, while no other is running.
  private func save(_ recording: URL) async -> Addition {
    // A Recording picked from Files lives outside the app's sandbox and can be
    // read only between these two calls.
    let isScoped = recording.startAccessingSecurityScopedResource()
    defer {
      if isScoped { recording.stopAccessingSecurityScopedResource() }
    }

    do {
      let digest = try await folder.digest(of: recording)
      if let existing = records.first(where: { $0.details.audioDigest == digest }) {
        return .alreadySaved(existing.entry)
      }
      guard await opensAsAudio(recording) else { return .failed(.unreadableRecording) }

      let record = Record(
        id: UUID(),
        details: EntryDetails(
          name: recording.deletingPathExtension().lastPathComponent, dateAdded: Date(),
          audioDigest: digest,
          // The extension is kept because it helps the system tell the format.
          audioFile: "audio.\(recording.pathExtension)",
          state: .waiting, turn: (turns.max() ?? 0) + 1))
      try await folder.add(recording, as: record.id, details: record.details)

      records.append(record)
      records.sort(by: Self.isNewer)
      workThroughQueue()
      return .added(record.entry)
    } catch {
      return .failed(.notSaved)
    }
  }

  /// Say whether `recording` can be opened the way a Transcription opens it,
  /// finding out away from the main actor.
  private nonisolated func opensAsAudio(_ recording: URL) async -> Bool {
    (try? BlockReader(recording: recording, blockLength: Block.sampleRate)) != nil
  }

  // MARK: - The queue

  /// The turns of the Entries that are waiting.
  private var turns: [Int] { records.compactMap(\.details.turn) }

  /// The waiting Entry whose turn comes first.
  private var next: Record? {
    records.filter { $0.details.state == .waiting }
      .min { ($0.details.turn ?? 0) < ($1.details.turn ?? 0) }
  }

  /// See to it that the queue is being worked through, if anything is in it.
  private func workThroughQueue() {
    guard worker == nil, next != nil else { return }
    worker = Task { await transcribeWaiting() }
  }

  /// Transcribe the waiting Entries one at a time until none is left.
  private func transcribeWaiting() async {
    defer { worker = nil }
    guard let transcriber = try? await transcriber() else { return }
    while next != nil {
      // The Action uses the same transcriber. Until it is done with it no
      // Entry has begun, and the person may yet change which goes first.
      await transcriber.waitUntilFree()
      if let next { await transcribe(next, with: transcriber) }
    }
  }

  /// Run the Transcription of one Entry, and record how it ended.
  private func transcribe(_ record: Record, with transcriber: Transcriber<R>) async {
    let id = record.id
    // If even this cannot be written, neither can the Transcript be, and a
    // crash would go unnoticed at the next launch.
    guard move(id, to: .transcribing) else {
      move(id, to: .failed)
      return
    }

    // Each update holds everything the ones before it did, so a screen that
    // falls behind the recognizer skips to the latest instead of queueing
    // them, and the recognizer never waits for the screen.
    let (updates, reports) = AsyncStream.makeStream(
      of: TranscriptionUpdate.self, bufferingPolicy: .bufferingNewest(1))
    let audio = folder.audio(of: id, details: record.details)
    let task = Task {
      defer { reports.finish() }
      return try await transcriber.transcribe(audio, following: { reports.yield($0) })
    }
    running = (id, task)
    for await latest in updates where running?.task == task {
      update(id) {
        $0.progress = latest.fraction
        $0.liveText = latest.text
      }
    }
    let outcome = await task.result

    // Once cancelled, the Entry may already be waiting to be tried again, so
    // how this Transcription ended no longer says anything about it.
    guard running?.task == task else { return }
    running = nil
    do {
      try folder.write(outcome.get(), by: model, of: id)
      move(id, to: .finished)
    } catch is CancellationError {
      move(id, to: .cancelled)
    } catch {
      move(id, to: .failed)
    }
  }

  // MARK: - Records

  /// Put the Entry `id` in `state`, giving it a `turn` if it is to wait, and
  /// return whether that could be written to disk.
  @discardableResult
  private func move(_ id: UUID, to state: Entry.State, turn: Int? = nil) -> Bool {
    update(id) {
      $0.details.state = state
      $0.details.turn = turn
      $0.progress = 0
      $0.liveText = LiveText()
    }
    guard let details = record(id)?.details else { return false }
    return (try? folder.write(details, of: id)) != nil
  }

  private func record(_ id: UUID) -> Record? {
    records.first { $0.id == id }
  }

  /// Change the Entry `id` in memory alone.
  private func update(_ id: UUID, _ change: (inout Record) -> Void) {
    guard let index = records.firstIndex(where: { $0.id == id }) else { return }
    change(&records[index])
  }

  /// Order the Entries for the list, the same way after every launch.
  private static func isNewer(_ one: Record, than other: Record) -> Bool {
    (one.details.dateAdded, one.id.uuidString) > (other.details.dateAdded, other.id.uuidString)
  }
}
