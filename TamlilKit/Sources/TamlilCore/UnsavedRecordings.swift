import Foundation
import Observation

/// Say what became of a Recording that another app shared to Tamlil.
public enum Arrival: Equatable, Sendable {
  /// Tamlil has it, and this Unsaved Recording or Entry is to be opened: its page or, for an
  /// Unsaved Recording that is not started, the screen that asks for its options. It may have been
  /// there before, whatever its state, if it holds the same audio.
  case kept(UUID)

  /// The file called `name` could not be kept, and nothing is listed for it.
  case notKept(name: String)
}

/// Take in the Recordings that other apps share to Tamlil, transcribe them once the person has
/// chosen the options, and keep each with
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

  /// How many Recordings were shared that are neither listed nor given up yet, which can take a
  /// while behind a large file.
  public private(set) var arrivalsUnderway = 0

  private let store: RecordingStore<R, UnsavedDetails>
  @ObservationIgnored private let library: Library<R>
  @ObservationIgnored private let container: URL

  /// The place of the next Recording among those that are arriving.
  @ObservationIgnored private var nextOrder = 0

  /// Open what is kept in `directory`, and carry on with what was waiting when the app was last
  /// closed, both here and in the `library`, in the order it was asked for. What was still
  /// arriving then is taken in after that. The directory has to be outside that of the
  /// `library`, and on the same volume.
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
    for (id, note) in store.files.readNotes() {
      nextOrder = note.order + 1
      takeInAgain(id, note)
    }
  }

  // MARK: - Arriving

  /// Take in `recording`, which another app has just shared. It is not transcribed before `start`.
  /// If Tamlil holds the same audio already, saved or not, that stays as it is and nothing is
  /// added.
  ///
  /// The file is brought in at once, since nobody says how long it stays where it is, and from
  /// then on it is not lost if the app is closed. It is listed, and `arrivals` tells of it,
  /// after it has been looked at, which takes a moment for a long one and is done away from the
  /// main actor.
  public func receive(_ recording: URL) {
    let id = UUID()
    let note = ArrivalNote(
      name: Entry.firstName(for: recording),
      audioFile: RecordingFiles<UnsavedDetails>.audioName(for: recording), dateArrived: Date(),
      order: nextOrder)
    nextOrder += 1
    let isHere = (try? bringIn(recording, as: id, with: note)) != nil
    takeIn(id) {
      self.arrivals.append(isHere ? await self.keep(id, note) : .notKept(name: note.name))
    }
  }

  /// Hand over what became of every Recording that has arrived since the last call.
  public func takeArrivals() -> [Arrival] {
    defer { arrivals = [] }
    return arrivals
  }

  /// Go on with the Recording `id`, which was still arriving when the app was closed, as its
  /// `note` says. The person did not share it just now, so it is not opened, and they are
  /// told only if it cannot be kept. It starts by itself only if an earlier version of Tamlil took
  /// its options with it.
  ///
  /// This is done once. Whatever stopped the app may have been the look at the Recording, so if
  /// it was begun again and is still here, it is listed without that. Nothing starts then: it
  /// is not started or, if it would have started by itself, interrupted.
  private func takeInAgain(_ id: UUID, _ note: ArrivalNote) {
    takeIn(id) {
      var arrival = Arrival.notKept(name: note.name)
      if note.wasTakenUpAgain {
        arrival = self.list(
          id,
          UnsavedDetails(
            note, digest: "", state: note.options == nil ? .notStarted : .interrupted, turn: nil))
      } else {
        var takenUp = note
        takenUp.wasTakenUpAgain = true
        // Without that a crash would go unnoticed at the next launch.
        if (try? self.store.files.write(takenUp, of: id)) != nil {
          arrival = await self.keep(id, note)
        }
      }
      if case .notKept = arrival { self.arrivals.append(arrival) }
    }
  }

  /// Do `work`, which lists the Recording `id` or gives it up, in its turn.
  private func takeIn(_ id: UUID, _ work: @escaping @MainActor () async -> Void) {
    arrivalsUnderway += 1
    library.inTurn {
      await work()
      self.store.files.removeIncoming(id)
      self.arrivalsUnderway -= 1
    }
  }

  /// List the Recording `id`, which was brought in with this `note`, unless the same audio is there
  /// already, and have it transcribed if the note has the options for that.
  private func keep(_ id: UUID, _ note: ArrivalNote) async -> Arrival {
    let audio = store.files.incomingAudio(of: id, note: note)
    guard let digest = try? await store.files.digest(of: audio) else {
      return .notKept(name: note.name)
    }
    if let holder = library.holder(of: digest) { return .kept(holder) }
    let (length, isUnreadable) = await measure(audio)
    let state: Entry.State =
      isUnreadable ? .failed : note.options == nil ? .notStarted : .waiting
    return list(
      id,
      UnsavedDetails(
        note, digest: digest, state: state, turn: state == .waiting ? store.order.last : nil,
        length: length, isUnreadable: isUnreadable))
  }

  /// List the Recording `id`, which was brought in, with these `details`, and have it
  /// transcribed if it is waiting.
  private func list(_ id: UUID, _ details: UnsavedDetails) -> Arrival {
    guard (try? store.files.finish(id, with: details)) != nil else {
      return .notKept(name: details.name)
    }
    store.insert(RecordingStore.Record(id: id, details: details))
    // For any other, those that wait for want of a speech model would start.
    if details.state == .waiting { store.order.joinLine() }
    return .kept(id)
  }

  /// Find out how long `audio` is, if it tells, and whether it is not audio at all.
  private func measure(_ audio: URL) async -> (length: TimeInterval?, isUnreadable: Bool) {
    do { return (try await store.files.length(of: audio), false) } catch { return (nil, true) }
  }

  /// Look at the Recording `id`, which was listed without that, now that the person has asked
  /// for something to be done with it. If the same audio is there by now, that is what stays,
  /// and `arrivals` leads to it.
  private func examine(_ id: UnsavedRecording.ID) async {
    guard let audio = store.audio(of: id), !isExamined(id),
      let digest = try? await store.files.digest(of: audio)
    else { return }
    if let holder = library.holder(of: digest) {
      if (try? store.remove(id)) != nil { arrivals.append(.kept(holder)) }
      return
    }
    let (length, isUnreadable) = await measure(audio)
    try? store.change(id) {
      $0.audioDigest = digest
      $0.length = length
      $0.isUnreadable = isUnreadable
      // One that is underway comes to that by itself.
      if isUnreadable, !$0.state.isUnderway { $0.state = .failed }
    }
  }

  private func isExamined(_ id: UnsavedRecording.ID) -> Bool {
    store.record(id)?.details.isExamined ?? true
  }

  /// Bring `recording` to where the Recording `id` is put together, with its `note`.
  private func bringIn(_ recording: URL, as id: UUID, with note: ArrivalNote) throws {
    let isScoped = recording.startAccessingSecurityScopedResource()
    defer {
      if isScoped { recording.stopAccessingSecurityScopedResource() }
    }
    let isOurs = Self.contains(container, recording)
    do {
      _ = try store.files.bringIn(recording, as: id, moving: isOurs)
      // Only now, or a copy that was cut short would be taken for the whole.
      try store.files.write(note, of: id)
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
  /// can be tried again there. One that is not started stays so in the Entry.
  ///
  /// It returns `nil` if there is no such Recording, perhaps because it was dismissed while
  /// this waited for another addition, or if it is not audio. It is never there already, since
  /// the same audio is held once. Unless it was added it stays as it is.
  public func save(_ id: UnsavedRecording.ID) async -> Addition? {
    if !isExamined(id) {
      await library.inTurn { await self.examine(id) }.value
      guard isExamined(id) else { return .failed(.notSaved) }
    }
    return await library.saveUnsaved(id)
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
      switch await save(recording.id) {
      case .added, .alreadySaved: break
      case .failed:
        left.insert(recording.id)
        isShortOfSpace = true
      // It was saved or dismissed by itself while this was under way, and does not count below,
      // or it turned out not to be audio.
      case nil: left.insert(recording.id)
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
  public func audio(of id: UnsavedRecording.ID) -> URL? { store.audio(of: id) }

  public func transcript(of id: UnsavedRecording.ID) -> Transcript? { store.transcript(of: id) }

  public func versions(of id: UnsavedRecording.ID) -> [TranscriptVersion] {
    store.files.versions(of: id)
  }

  public func show(_ model: ModelID, in id: UnsavedRecording.ID) { store.show(model, in: id) }

  public func transcribe(_ id: UnsavedRecording.ID, with model: ModelID) {
    store.transcribe(id, with: model)
  }

  public func cancelAnotherTranscription(of id: UnsavedRecording.ID) {
    store.cancelAnotherTranscription(of: id)
  }

  public func labelling(of id: UnsavedRecording.ID) -> Labelling? { store.labelling(of: id) }

  @discardableResult
  public func nameSpeaker(
    _ voice: Int, as name: String, in labelling: Labelling, of id: UnsavedRecording.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.name(voice, name) }
  }

  @discardableResult
  public func mergeSpeakers(
    _ one: Speaker, _ other: Speaker, in labelling: Labelling, of id: UnsavedRecording.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.merge(one, with: other) }
  }

  @discardableResult
  public func separateSpeaker(
    _ voice: Int, in labelling: Labelling, of id: UnsavedRecording.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.separate(voice) }
  }

  @discardableResult
  public func limitSpeakers(
    to limit: Int?, in labelling: Labelling, of id: UnsavedRecording.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.limitSpeakers(to: limit) }
  }

  /// Show the Transcript of the Unsaved Recording `id` with or without timestamps from now on,
  /// also in the Entry it may become.
  public func includeTimestamps(_ included: Bool, in id: UnsavedRecording.ID) {
    store.includeTimestamps(included, in: id)
  }

  /// Show the Transcript of the Unsaved Recording `id` with or without its Speakers from now on,
  /// also in the Entry it may become.
  public func includeSpeakers(_ included: Bool, in id: UnsavedRecording.ID) {
    store.includeSpeakers(included, in: id)
  }

  /// Stop the Transcription of the Unsaved Recording `id`, which stays, and can be tried again, or
  /// only its Speaker Detection if the text is there.
  public func cancel(_ id: UnsavedRecording.ID) { store.cancel(id) }

  public func start(
    _ id: UnsavedRecording.ID, options: TranscriptionOptions, tags: Set<Tag.ID>
  ) {
    guard store.record(id)?.details.state == .notStarted else { return }
    store.start(id, options: options, tags: library.existingTags(tags))
    if !isExamined(id) { library.inTurn { await self.examine(id) } }
  }

  public func tryAgain(_ id: UnsavedRecording.ID) {
    guard store.record(id)?.recording.canBeTriedAgain == true else { return }
    store.tryAgain(id)
    if !isExamined(id) { library.inTurn { await self.examine(id) } }
  }

  public func summary(of id: UnsavedRecording.ID) -> Summary? { store.files.summary(of: id) }

  public func summarize(_ id: UnsavedRecording.ID, description: String?) {
    store.summarize(id, description: description)
  }

  public func cancelSummary(_ id: UnsavedRecording.ID) { store.cancelSummary(id) }
}

extension UnsavedDetails {
  /// Make those of a Recording that arrived as `note` says.
  fileprivate init(
    _ note: ArrivalNote, digest: String, state: Entry.State, turn: Int?,
    length: TimeInterval? = nil, isUnreadable: Bool = false
  ) {
    let options = note.options ?? TranscriptionOptions()
    self.init(
      name: note.name, dateAdded: note.dateArrived, audioDigest: digest,
      audioFile: note.audioFile, state: state, turn: turn,
      includesTimestamps: options.includesTimestamps, length: length, isUnreadable: isUnreadable,
      detectsSpeakers: options.detectsSpeakers)
  }
}

extension RecordingStore.Record where Details == UnsavedDetails {
  var recording: UnsavedRecording {
    UnsavedRecording(
      id: id, name: details.name, dateAdded: details.dateAdded, length: details.length,
      openingLine: openingLine, state: details.state, speakers: details.speakers,
      progress: progress, liveText: liveText, options: details.options,
      hasSummary: hasSummary, summaryStage: summaryStage, shownModel: details.shownModel,
      anotherTranscription: anotherTranscription,
      anotherTranscriptCount: anotherTranscriptCount, tags: tags,
      isUnreadable: details.isUnreadable)
  }
}
