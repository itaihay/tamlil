import Foundation
import Observation

/// Keep the Recordings of one place, with what is on disk of each and what the Line is doing
/// about it: those that have an Entry, or those that are not saved.
///
/// Whatever is on disk is there before it is shown, so that a store made on files that an
/// earlier one used carries on from where that one was closed.
@MainActor
@Observable
final class RecordingStore<R: Recognizer & Sendable, Details: RecordingDetails>: TurnTaker {
  /// One Recording: what is on disk, and how far the work on it has got.
  struct Record {
    let id: UUID
    var details: Details
    var progress = 0.0
    var liveText = LiveText()
    var hasSummary = false
    var summaryStage = SummaryStage.idle
    var anotherTranscription = AnotherTranscription.none

    /// Its opening line, unless there was no speech.
    var openingLine: String? { details.openingLine.flatMap { $0.isEmpty ? nil : $0 } }

    /// Whether it is waiting or being transcribed.
    var isUnderway: Bool { details.state.isUnderway }
  }

  /// All of them, the most recently added first.
  private(set) var records: [Record]

  let files: RecordingFiles<Details>
  let line: Line<R>
  let player: Player?

  /// Return what writes a Summary that is asked for now, if there is anything.
  let writer: @MainActor () -> (any SummaryWriter)?

  /// The order of all that are waiting, here and in the other stores that go by it.
  let order: Turns

  /// Return what the player knows a Recording by.
  private let playable: (UUID) -> PlayableRecording

  /// Called when a Transcript or a Summary was saved, or another Transcript is shown, which
  /// changes what is to be found.
  @ObservationIgnored var onNewText: (() -> Void)?

  /// The Transcription of each Recording that has one in the Line, until it ends.
  @ObservationIgnored private var transcriptions: [UUID: Transcription] = [:]

  /// The Transcription of each Recording that has one in the Line for another Transcript than
  /// the one it has, until it ends.
  @ObservationIgnored private var otherTranscriptions: [UUID: Transcription] = [:]

  /// The Summary of each Recording that has one in the Line, with what it was asked for
  /// and the model that writes it, until it ends.
  @ObservationIgnored private var summaries:
    [UUID: (work: SummaryWork, request: SummaryRequest, model: ModelID)] = [:]

  /// How often the Summary of each Recording was saved since the store was opened.
  @ObservationIgnored private(set) var summaryRevisions: [UUID: Int] = [:]

  /// Open what is kept in `files`. Nothing is put in the Line before `order.joinLine()`.
  ///
  /// `order` is shared by every store whose Recordings wait in the same Line.
  init(
    files: RecordingFiles<Details>, line: Line<R>, player: Player?,
    writer: @escaping @MainActor () -> (any SummaryWriter)?, order: Turns,
    playable: @escaping (UUID) -> PlayableRecording
  ) {
    self.files = files
    self.line = line
    self.player = player
    self.writer = writer
    self.order = order
    self.playable = playable

    files.removeLeftovers()
    records = files.readAll().map {
      Record(id: $0.id, details: $0.details, hasSummary: files.summary(of: $0.id) != nil)
    }
    records.sort(by: Self.isNewer)

    // Whatever stopped the app may have been the Recording itself, so these
    // are left for the person to try again and not taken up at every launch.
    for record in records where record.details.state == .transcribing {
      move(record.id, to: .interrupted)
    }
    order.include(self)
  }

  // MARK: - The Recordings

  func record(_ id: UUID) -> Record? {
    records.first { $0.id == id }
  }

  func record(holding digest: String) -> Record? {
    records.first { $0.details.audioDigest == digest }
  }

  /// List `record`, which is on disk by now.
  func insert(_ record: Record) {
    records.append(record)
    records.sort(by: Self.isNewer)
  }

  /// Change the details of the Recording `id`, on disk and then in memory.
  ///
  /// - Throws: When they could not be written. Nothing has changed then.
  func change(_ id: UUID, _ change: (inout Details) -> Void) throws {
    guard var details = record(id)?.details else { return }
    change(&details)
    try files.write(details, of: id)
    changeInMemory(id) { $0 = details }
  }

  /// Change the details of the Recording `id` in memory, and on disk if that can be done, for
  /// what may as well be lost once the app is closed.
  func changeForNow(_ id: UUID, _ change: (inout Details) -> Void) {
    changeInMemory(id, change)
    guard let record = record(id) else { return }
    try? files.write(record.details, of: id)
  }

  /// Change the details of the Recording `id` in memory alone.
  func changeInMemory(_ id: UUID, _ change: (inout Details) -> Void) {
    update(id) { change(&$0.details) }
  }

  /// Show the Transcript of the Recording `id` with or without timestamps from now on.
  ///
  /// The choice holds until the app is closed even if it cannot be written to
  /// disk, since what is at stake is only how the text looks.
  func includeTimestamps(_ included: Bool, in id: UUID) {
    changeForNow(id) { $0.options.includesTimestamps = included }
  }

  /// Read the Transcript of the Recording `id`, or return `nil` if it has none that
  /// can be read.
  func transcript(of id: UUID) -> Transcript? {
    files.transcript(of: id, preferring: record(id)?.details.shownModel ?? line.model)
  }

  /// Show the Transcript that `model` made of the Recording `id` from now on, if there is one.
  func show(_ model: ModelID, in id: UUID) {
    guard record(id)?.details.state == .finished,
      files.versions(of: id).contains(where: { $0.model == model }),
      let transcript = files.transcript(of: id, preferring: model)
    else { return }
    changeForNow(id) {
      $0.shownModel = model
      $0.openingLine = transcript.openingLine
    }
    onNewText?()
  }

  /// Return where the audio of the Recording `id` is, or `nil` if it is not here.
  func audio(of id: UUID) -> URL? {
    record(id).map { files.audio(of: id, details: $0.details) }
  }

  /// Remove the Recording `id` for good, with everything there is of it, stopping the work on
  /// it and stopping it if it is playing.
  ///
  /// - Throws: When the files cannot be removed. It is then left as it was, and so is its
  ///   Transcription. If it was playing it is paused.
  func remove(_ id: UUID) throws {
    guard record(id) != nil else { return }
    player?.letGo(of: playable(id))
    // Of the rest, the only step that can fail goes first. A running
    // Transcription has no chance to miss its audio, because it is stopped
    // before anything else happens on this actor.
    try files.remove(id)
    player?.forget(playable(id))
    records.removeAll { $0.id == id }
    transcriptions[id]?.cancel()
    otherTranscriptions[id]?.cancel()
    summaries[id]?.work.cancel()
  }

  /// Let go of the Recording `id`, which is in another store by now. If its files cannot be
  /// removed they are the next time it is opened, since that store has one of the same id.
  ///
  /// With `keepingAudio`, the audio stays where it is, for a Transcription that is to read it
  /// from there. `files.remove(_:)` has to be called once that has ended.
  func letGo(of id: UUID, keepingAudio: Bool = false) {
    records.removeAll { $0.id == id }
    transcriptions[id] = nil
    otherTranscriptions[id] = nil
    summaries[id] = nil
    if keepingAudio {
      try? files.disown(id)
    } else {
      try? files.remove(id)
    }
  }

  /// Take over the Recording `id` from another store, with its audio, its Transcripts, its
  /// Summary and whatever is being done about either, and these `details`. It plays on if it
  /// is playing.
  ///
  /// It is here before it is gone from there, on disk too, so that it is never lost.
  ///
  /// - Throws: When it could not be written. Nothing has changed then.
  func takeOver<Other>(
    _ id: UUID, from other: RecordingStore<R, Other>, as details: Details
  ) throws {
    guard let former = other.record(id) else { return }
    try files.link(id, from: other.files, details: details)
    insert(
      Record(
        id: id, details: details, progress: former.progress, liveText: former.liveText,
        hasSummary: former.hasSummary, summaryStage: former.summaryStage,
        anotherTranscription: former.anotherTranscription))
    let transcription = other.transcriptions[id]
    // Only what has a Transcript has another one made, so there are never both.
    let otherTranscription = other.otherTranscriptions[id]
    // The Line was given the audio where it was, and opens it when its turn comes. Every
    // later try is given the one that is here.
    let otherFiles = other.files
    if let transcription {
      follow(transcription, of: id) { try? otherFiles.remove(id) }
    }
    if let otherTranscription {
      followOther(otherTranscription, of: id) { try? otherFiles.remove(id) }
    }
    if let (work, request, model) = other.summaries[id] {
      follow(work, for: request, by: model, of: id)
    }
    player?.handOver(
      other.playable(id), to: playable(id), in: files.audio(of: id, details: details))
    other.letGo(of: id, keepingAudio: transcription != nil || otherTranscription != nil)
  }

  private func update(_ id: UUID, _ change: (inout Record) -> Void) {
    guard let index = records.firstIndex(where: { $0.id == id }) else { return }
    change(&records[index])
  }

  /// Order the Recordings for the list, the same way after every launch.
  private static func isNewer(_ one: Record, than other: Record) -> Bool {
    (one.details.dateAdded, one.id.uuidString) > (other.details.dateAdded, other.id.uuidString)
  }

  // MARK: - The Line

  var turns: [Int] { records.compactMap(\.details.turn) }

  var outsideLine: [(id: UUID, turn: Int)] {
    records.filter { $0.details.state == .waiting && transcriptions[$0.id] == nil }
      .map { ($0.id, $0.details.turn ?? 0) }
  }

  /// How many pieces of work go before the Transcription of the Recording `id`, which is waiting
  /// or running.
  func aheadCount(of id: UUID) -> Int {
    if let transcription = transcriptions[id] { return line.aheadCount(of: transcription) }
    // For want of a speech model it is outside the Line, and goes to the end of that in its turn.
    return line.underwayCount + order.outsideLineCount(before: record(id)?.details.turn ?? 0)
  }

  /// Transcribe the Recording `id` again from its saved audio, next in turn, if its
  /// Transcription ended without a Transcript.
  func tryAgain(_ id: UUID) {
    guard record(id)?.details.state.canBeTriedAgain == true else { return }
    move(id, to: .waiting, turn: order.next)
    joinLine(with: id, .next)
    order.joinLine()
  }

  /// Stop the Transcription of the Recording `id`, or skip its turn if it is still
  /// waiting. Any other is left as it is.
  func cancel(_ id: UUID) {
    guard record(id)?.isUnderway == true else { return }
    // One that no speech model could be loaded for is waiting outside the Line.
    guard let transcription = transcriptions[id] else {
      move(id, to: .cancelled)
      return
    }
    transcription.cancel()
  }

  /// Ask the Line to transcribe the Recording `id`, and keep it up to date with
  /// what comes of it.
  func joinLine(with id: UUID, _ position: LinePosition) {
    guard let audio = audio(of: id) else { return }
    follow(line.transcribe(audio, position, for: .screen), of: id)
  }

  /// Keep the Recording `id` up to date with its `transcription`, in place of whoever did so
  /// before, and save what comes of it. `cleanUp` is called when that is done.
  private func follow(
    _ transcription: Transcription, of id: UUID, cleanUp: @escaping () -> Void = {}
  ) {
    transcriptions[id] = transcription
    transcription.onStart = { self.started(id) }
    transcription.onUpdate = { latest in
      self.update(id) {
        $0.progress = latest.fraction
        $0.liveText = latest.text
      }
    }
    transcription.onEnd = { ending in
      self.ended(id, as: ending, transcription)
      cleanUp()
    }
  }

  /// Record that the turn of the Recording `id` has come.
  private func started(_ id: UUID) {
    // If even this cannot be written, neither can the Transcript be, and a
    // crash would go unnoticed at the next launch.
    guard !move(id, to: .transcribing) else { return }
    transcriptions[id]?.cancel()
    move(id, to: .failed)
  }

  /// Record how the Transcription of the Recording `id` ended, which changes nothing if
  /// that is because it was removed.
  private func ended(
    _ id: UUID, as ending: TranscriptionEnding, _ transcription: Transcription
  ) {
    transcriptions[id] = nil
    switch ending {
    case .finished(let transcript):
      do {
        try keep(transcript, of: transcription, in: id)
        move(id, to: .finished)
        onNewText?()
      } catch {
        move(id, to: .failed)
      }
    case .cancelled: move(id, to: .cancelled)
    case .failed(.interrupted): move(id, to: .interrupted)
    // It stays waiting, and keeps its turn.
    case .failed(.modelUnavailable): break
    case .failed: move(id, to: .failed)
    }
  }

  /// Save `transcript`, which came of `transcription`, as one of the Recording `id`. It is
  /// shown from now on, once the details are written.
  private func keep(
    _ transcript: Transcript, of transcription: Transcription, in id: UUID
  ) throws {
    try files.write(
      transcript, by: transcription.model,
      in: transcription.timeTaken.map { $0 / .seconds(1) }, of: id)
    changeInMemory(id) {
      $0.openingLine = transcript.openingLine
      $0.shownModel = transcription.model
    }
  }

  // MARK: - Another Transcript

  /// Transcribe the Recording `id`, which has a Transcript, with `model` as well, next in turn.
  ///
  /// Nothing happens if there is a Transcript by that model, or if another is on its way. What
  /// is on disk changes only once the new one is there.
  func transcribe(_ id: UUID, with model: ModelID) {
    guard record(id)?.details.state == .finished, otherTranscriptions[id] == nil,
      !files.versions(of: id).contains(where: { $0.model == model }), let audio = audio(of: id)
    else { return }
    update(id) { $0.anotherTranscription = .waiting }
    followOther(line.transcribe(audio, .next, for: .screen, with: model), of: id)
  }

  /// Stop transcribing the Recording `id` with another model, or skip its turn.
  func cancelAnotherTranscription(of id: UUID) { otherTranscriptions[id]?.cancel() }

  /// Keep the Recording `id` up to date with its `transcription` for another Transcript, as
  /// `follow(_:of:cleanUp:)` does with the first.
  private func followOther(
    _ transcription: Transcription, of id: UUID, cleanUp: @escaping () -> Void = {}
  ) {
    otherTranscriptions[id] = transcription
    transcription.onStart = { self.update(id) { $0.anotherTranscription = .running(0) } }
    transcription.onUpdate = { latest in
      self.update(id) { $0.anotherTranscription = .running(latest.fraction) }
    }
    transcription.onEnd = { ending in
      self.otherTranscriptions[id] = nil
      let outcome = self.outcome(of: ending, transcription, in: id)
      self.update(id) { $0.anotherTranscription = outcome }
      if case .finished = ending { self.onNewText?() }
      cleanUp()
    }
  }

  /// Save what came of the `transcription` for another Transcript of the Recording `id`, and
  /// return what there is to say of it from now on.
  private func outcome(
    of ending: TranscriptionEnding, _ transcription: Transcription, in id: UUID
  ) -> AnotherTranscription {
    switch ending {
    case .cancelled: return .none
    case .failed(let failure): return .failed(failure)
    case .finished(let transcript):
      guard record(id) != nil else { return .none }
      do {
        try keep(transcript, of: transcription, in: id)
        changeForNow(id) { _ in }
        return .none
      } catch {
        return .failed(.notSaved)
      }
    }
  }

  /// Put the Recording `id` in `state`, giving it a `turn` if it is to wait, and
  /// return whether that could be written to disk.
  @discardableResult
  private func move(_ id: UUID, to state: Entry.State, turn: Int? = nil) -> Bool {
    update(id) {
      $0.details.state = state
      $0.details.turn = turn
      $0.progress = 0
      $0.liveText = LiveText()
    }
    guard let record = record(id) else { return false }
    return (try? files.write(record.details, of: id)) != nil
  }

  // MARK: - Summaries

  /// Make a Summary of the Recording `id` from its Transcript, at the end of the Line, helped
  /// by what the person wrote of it in `description`, if anything.
  ///
  /// Nothing happens if there is no speech to summarize or nothing to write with, or if a
  /// Summary of it is being made already.
  func summarize(_ id: UUID, description: String?) {
    guard summaries[id] == nil, let record = record(id),
      record.details.state == .finished, record.openingLine != nil,
      let writer = writer(), let transcript = transcript(of: id)
    else { return }
    let request = SummaryRequest(
      summarizing: transcript, by: writer.templates.summary, description: description)
    let work = line.summarize(request, with: writer, .atEnd, for: .screen)
    update(id) { $0.summaryStage = .waiting }
    follow(work, for: request, by: writer.model, of: id)
  }

  /// Stop making the Summary of the Recording `id`, or skip its turn if it is still waiting.
  func cancelSummary(_ id: UUID) { summaries[id]?.work.cancel() }

  /// Keep the Recording `id` up to date with the `work` that `model` does on its Summary, and
  /// save what comes of it.
  private func follow(
    _ work: SummaryWork, for request: SummaryRequest, by model: ModelID, of id: UUID
  ) {
    summaries[id] = (work, request, model)
    work.onStart = { self.update(id) { $0.summaryStage = .making(SummaryUpdate(fraction: 0)) } }
    work.onUpdate = { latest in self.update(id) { $0.summaryStage = .making(latest) } }
    work.onEnd = { ending in
      self.summaries[id] = nil
      switch Summary.made(by: model, for: request, ending: ending) {
      case .success(let summary): self.keep(summary, of: id)
      case .failure(let failure): self.update(id) { $0.summaryStage = .ended(failure) }
      }
    }
  }

  /// Save `summary` as that of the Recording `id`, in place of any it had.
  private func keep(_ summary: Summary, of id: UUID) {
    do {
      try files.write(summary, of: id)
      summaryRevisions[id, default: 0] += 1
      update(id) {
        $0.hasSummary = true
        $0.summaryStage = .idle
      }
      onNewText?()
    } catch {
      update(id) { $0.summaryStage = .ended(.notSaved) }
    }
  }
}
