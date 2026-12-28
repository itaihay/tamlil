import Foundation
import Observation

/// How often each text of a Recording was saved since the app was opened.
struct TextRevisions: Sendable {
  var transcript = 0
  var summary = 0
}

/// The Speakers of a Recording were to be named, and it has no Labelling that can be read.
private struct NoLabelling: Error {}

/// A Transcription that is in the Line, or a Speaker Detection alone.
private struct UnderwayTranscription {
  let work: Transcription

  /// Whether Speakers are to be detected in it.
  let speakers: SpeakerRequest

  /// The model of the Transcript whose Speakers are detected, to which the Labelling belongs.
  let transcriptModel: ModelID

  /// Whether its Transcript has yet to be saved.
  var savesTranscript: Bool
}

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

    /// Its opening line, unless there was no speech.
    var openingLine: String? { details.openingLine.flatMap { $0.isEmpty ? nil : $0 } }

    /// Whether its text is being recognized, or its Speakers are being detected.
    var isRunning: Bool { details.state == .transcribing || details.speakers == .detecting }

    /// Whether either has yet to be given its turn.
    var isWaiting: Bool { details.state == .waiting || details.speakers == .waiting }

    /// Whether it is waiting or running.
    var isUnderway: Bool { isWaiting || isRunning }

    /// Whether it has a Transcript, which nothing that is done about its Speakers takes away.
    var hasTranscript: Bool { details.state == .finished }
  }

  /// All of them, the most recently added first.
  private(set) var records: [Record]

  let files: RecordingFiles<Details>
  let model: ModelID
  let line: Line<R>
  let player: Player?

  /// Return what writes a Summary that is asked for now, if there is anything.
  let writer: @MainActor () -> (any SummaryWriter)?

  /// The order of all that are waiting, here and in the other stores that go by it.
  let order: Turns

  /// Return what the player knows a Recording by.
  private let playable: (UUID) -> PlayableRecording

  /// Called when a Transcript or a Summary was saved, which is more to be found.
  @ObservationIgnored var onNewText: (() -> Void)?

  /// What the Line was asked to do for each Recording, until it ends.
  @ObservationIgnored private var transcriptions: [UUID: UnderwayTranscription] = [:]

  /// The Summary of each Recording that has one in the Line, with what it was asked for
  /// and the model that writes it, until it ends.
  @ObservationIgnored private var summaries:
    [UUID: (work: SummaryWork, request: SummaryRequest, model: ModelID)] = [:]

  /// How often the texts of each Recording were saved since the store was opened.
  @ObservationIgnored private(set) var revisions: [UUID: TextRevisions] = [:]

  /// Which model made the Transcript that is shown of each Recording, as far as that was read.
  /// Reading it again only for this would take long for hours of speech.
  @ObservationIgnored private var transcriptModels: [UUID: ModelID] = [:]

  /// Open what is kept in `files`. Nothing is put in the Line before `order.joinLine()`.
  ///
  /// `model` identifies the speech model behind the `line`, for the Transcripts it makes.
  /// `order` is shared by every store whose Recordings wait in the same Line.
  init(
    files: RecordingFiles<Details>, model: ModelID, line: Line<R>, player: Player?,
    writer: @escaping @MainActor () -> (any SummaryWriter)?, order: Turns,
    playable: @escaping (UUID) -> PlayableRecording
  ) {
    self.files = files
    self.model = model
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
    for record in records where record.details.speakers == .detecting {
      // Unless it was over, and only that was not written any more.
      moveSpeakers(of: record.id, to: hasCurrentLabelling(record.id) ? .done : .interrupted)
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

  /// Show the Transcript of the Recording `id` with or without its Speakers from now on, for as
  /// long as `includeTimestamps(_:in:)`.
  func includeSpeakers(_ included: Bool, in id: UUID) {
    changeForNow(id) { $0.options.includesSpeakers = included }
  }

  /// Read the Transcript of the Recording `id`, or return `nil` if it has none that
  /// can be read.
  func transcript(of id: UUID) -> Transcript? {
    let saved = files.savedTranscript(of: id, preferring: model)
    transcriptModels[id] = saved?.model
    return saved?.transcript
  }

  /// Return which model made that Transcript, or `nil` if there is none that can be read.
  private func transcriptModel(of id: UUID) -> ModelID? {
    if transcriptModels[id] == nil { _ = transcript(of: id) }
    return transcriptModels[id]
  }

  /// Read the Labelling of that Transcript, or return `nil` if it has none that can be read.
  func labelling(of id: UUID) -> Labelling? {
    transcriptModel(of: id).flatMap {
      files.labelling(of: id, preferring: line.speakerModels, ofTranscriptBy: $0)
    }
  }

  /// Whether that Transcript has a Labelling by the speaker models there are now.
  private func hasCurrentLabelling(_ id: UUID) -> Bool {
    guard let models = line.speakerModels else { return false }
    return labelling(of: id)?.models == models
  }

  /// Call the Speaker who is `voice` in `labelling` by the `name` that was typed, or by their
  /// number if that is blank, in the Recording `id`, and return its Labelling as it is now.
  ///
  /// It is `nil` if `labelling`, which the person was looking at, is not what was heard any more.
  /// Nothing is changed then, since the same voice may be somebody else by now.
  ///
  /// - Throws: When it could not be written. Nothing has changed then.
  func nameSpeaker(
    _ voice: Int, as name: String, in labelling: Labelling, of id: UUID
  ) throws -> Labelling? {
    guard
      let transcriptModel = transcriptModel(of: id), let saved = self.labelling(of: id)
    else { throw NoLabelling() }
    guard saved.isSameDetection(as: labelling) else { return nil }
    var changed = saved
    changed.name(voice, name)
    if changed != saved { try files.write(changed, ofTranscriptBy: transcriptModel, of: id) }
    return changed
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
    transcriptModels[id] = nil
    transcriptions[id]?.work.cancel()
    summaries[id]?.work.cancel()
  }

  /// Let go of the Recording `id`, which is in another store by now. If its files cannot be
  /// removed they are the next time it is opened, since that store has one of the same id.
  ///
  /// With `keepingAudio`, the audio stays where it is, for a Transcription that is to read it
  /// from there. `files.remove(_:)` has to be called once that has ended.
  func letGo(of id: UUID, keepingAudio: Bool = false) {
    records.removeAll { $0.id == id }
    transcriptModels[id] = nil
    transcriptions[id] = nil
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
        hasSummary: former.hasSummary, summaryStage: former.summaryStage))
    let transcription = other.transcriptions[id]
    if let transcription {
      // It may be another choice than the one it was shared with.
      transcription.speakers.isOn = details.options.detectsSpeakers
      // The Line was given the audio where it was, and opens it when its turn comes, and once
      // more to detect Speakers. Every later try is given the one that is here.
      let files = other.files
      follow(transcription, of: id) { try? files.remove(id) }
    }
    if let (work, request, model) = other.summaries[id] {
      follow(work, for: request, by: model, of: id)
    }
    player?.handOver(
      other.playable(id), to: playable(id), in: files.audio(of: id, details: details))
    other.letGo(of: id, keepingAudio: transcription != nil)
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
    records.filter { $0.isWaiting && transcriptions[$0.id] == nil }
      .map { ($0.id, $0.details.turn ?? 0) }
  }

  /// How many pieces of work go before the Transcription of the Recording `id`, which is waiting
  /// or running.
  func aheadCount(of id: UUID) -> Int {
    if let transcription = transcriptions[id] { return line.aheadCount(of: transcription.work) }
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

  /// Detect the Speakers of the Recording `id`, which has its Transcript, at the end of the Line.
  /// What it is asked for is kept, so that it is still waiting after a restart.
  func detectSpeakers(of id: UUID) {
    changeInMemory(id) { $0.options.detectsSpeakers = true }
    moveSpeakers(of: id, to: .waiting, turn: order.last)
    order.joinLine()
  }

  /// Stop the Transcription of the Recording `id`, or skip its turn if it is still
  /// waiting. Text that is saved by then stays. Any other is left as it is.
  func cancel(_ id: UUID) {
    guard let record = record(id), record.isUnderway else { return }
    // One that no speech model could be loaded for is waiting outside the Line.
    guard let transcription = transcriptions[id] else {
      if record.hasTranscript {
        moveSpeakers(of: id, to: .cancelled)
      } else {
        move(id, to: .cancelled)
      }
      return
    }
    transcription.work.cancel()
  }

  /// Ask the Line to transcribe the Recording `id`, and keep it up to date with
  /// what comes of it. If it has a Transcript with the times of its words, only its Speakers
  /// are detected.
  func joinLine(with id: UUID, _ position: LinePosition) {
    guard let record = record(id), let audio = audio(of: id) else { return }
    let speakers = SpeakerRequest(isOn: record.details.options.detectsSpeakers)
    var known = record.hasTranscript ? files.savedTranscript(of: id, preferring: model) : nil
    if known?.transcript.hasWordTimes == false { known = nil }
    let work = line.transcribe(
      audio, position, for: .screen, speakers: speakers, knowing: known?.transcript)
    follow(
      UnderwayTranscription(
        work: work, speakers: speakers, transcriptModel: known?.model ?? model,
        savesTranscript: known == nil),
      of: id)
  }

  /// Keep the Recording `id` up to date with `underway`, in place of whoever did so
  /// before, and save what comes of it. `cleanUp` is called when that is done.
  private func follow(
    _ underway: UnderwayTranscription, of id: UUID, cleanUp: @escaping () -> Void = {}
  ) {
    transcriptions[id] = underway
    let transcription = underway.work
    transcription.onStart = { self.started(id) }
    transcription.onUpdate = { latest in
      // Every one after the first has it too.
      if let transcript = latest.transcript, self.transcriptions[id]?.savesTranscript == true {
        guard self.keep(transcript, of: id, detectingSpeakers: true) else {
          self.transcriptions[id]?.work.cancel()
          self.fail(id)
          return
        }
        self.transcriptions[id]?.savesTranscript = false
      }
      self.update(id) {
        $0.progress = latest.fraction
        // One that is transcribed again has its Transcript to show.
        $0.liveText = $0.hasTranscript ? LiveText() : latest.text
      }
    }
    transcription.onEnd = { ending in
      self.ended(id, as: ending)
      cleanUp()
    }
  }

  /// Record that the turn of the Recording `id` has come.
  private func started(_ id: UUID) {
    // If even this cannot be written, neither can the Transcript be, and a
    // crash would go unnoticed at the next launch.
    let isWritten =
      record(id)?.hasTranscript == true
      ? moveSpeakers(of: id, to: .detecting) : move(id, to: .transcribing)
    guard !isWritten else { return }
    transcriptions[id]?.work.cancel()
    fail(id)
  }

  /// Record how the Transcription of the Recording `id` ended, which changes nothing if
  /// that is because it was removed.
  private func ended(_ id: UUID, as ending: TranscriptionEnding) {
    guard let underway = transcriptions.removeValue(forKey: id) else { return }
    // With a Transcript, only the Speakers are at stake.
    let hasText = record(id)?.hasTranscript == true
    switch ending {
    case .finished(let transcribed):
      guard
        !underway.savesTranscript
          || keep(transcribed.transcript, of: id, detectingSpeakers: false)
      else { return fail(id) }
      switch transcribed.speakers {
      case .found(let labelling):
        let isSaved =
          (try? keep(labelling, ofTranscriptBy: underway.transcriptModel, of: id)) != nil
        moveSpeakers(of: id, to: isSaved ? .done : .failed)
      case .failed: moveSpeakers(of: id, to: .failed)
      case nil: break
      }
    // It stays waiting, and keeps its turn.
    case .failed(.modelUnavailable): break
    case .cancelled where hasText: moveSpeakers(of: id, to: .cancelled)
    case .failed(.interrupted) where hasText: moveSpeakers(of: id, to: .interrupted)
    case .cancelled: move(id, to: .cancelled)
    case .failed(.interrupted): move(id, to: .interrupted)
    case .failed: fail(id)
    }
  }

  /// Record that what was being done about the Recording `id` failed: its Speaker Detection if it
  /// has a Transcript, and otherwise its Transcription.
  private func fail(_ id: UUID) {
    if record(id)?.hasTranscript == true {
      moveSpeakers(of: id, to: .failed)
    } else {
      move(id, to: .failed)
    }
  }

  /// Save `transcript` as that of the Recording `id`, which is finished then, and return whether
  /// that could be done. With `detectingSpeakers` its Speakers are detected from now on.
  ///
  /// A Transcript that it has already is replaced, but not by one in which no words were
  /// recognized. When this returns false it is as it was.
  private func keep(_ transcript: Transcript, of id: UUID, detectingSpeakers: Bool) -> Bool {
    if record(id)?.hasTranscript == true, transcript.segments.isEmpty { return false }
    guard (try? files.write(transcript, by: model, of: id)) != nil else { return false }
    transcriptModels[id] = model
    revisions[id, default: TextRevisions()].transcript += 1
    changeInMemory(id) {
      $0.openingLine = transcript.openingLine
      $0.speakers = detectingSpeakers ? .detecting : nil
    }
    move(id, to: .finished)
    onNewText?()
    return true
  }

  /// Save `labelling` for the Transcript that `transcriptModel` made of the Recording `id`, in
  /// place of what the same speaker models heard before.
  ///
  /// The names given to that stay if the same was heard, as when the app was closed right after
  /// it was saved. Otherwise a voice may be somebody else now, and a wrong name is worse than none.
  private func keep(
    _ labelling: Labelling, ofTranscriptBy transcriptModel: ModelID, of id: UUID
  ) throws {
    if let former = files.labelling(
      by: labelling.models, ofTranscriptBy: transcriptModel, of: id),
      former.isSameDetection(as: labelling)
    {
      return
    }
    try files.write(labelling, ofTranscriptBy: transcriptModel, of: id)
  }

  /// Record that Speaker Detection for the Recording `id` stands at `state`, giving it a `turn`
  /// if it is to wait, and return whether that could be written to disk.
  @discardableResult
  private func moveSpeakers(of id: UUID, to state: SpeakerState, turn: Int? = nil) -> Bool {
    update(id) {
      $0.details.speakers = state
      $0.details.turn = turn
      $0.progress = 0
    }
    return write(id)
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
    return write(id)
  }

  /// Write the details of the Recording `id` as they are now, and return whether that could be
  /// done.
  private func write(_ id: UUID) -> Bool {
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
      revisions[id, default: TextRevisions()].summary += 1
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
