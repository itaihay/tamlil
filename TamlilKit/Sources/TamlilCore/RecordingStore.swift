import Foundation
import Observation

/// How often each text of a Recording was saved since the app was opened.
struct TextRevisions: Sendable {
  var transcript = 0
  var summary = 0
}

/// The Speakers of a Recording were to be named or merged, and it has no Labelling that can be
/// read.
private struct NoLabelling: Error {}

/// A Transcription that is in the Line, or a Speaker Detection alone.
private struct UnderwayTranscription {
  let work: Transcription

  /// Whether Speakers are to be detected in it.
  let speakers: SpeakerRequest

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
    var anotherTranscription = AnotherTranscription.none
    var anotherTranscriptCount = 0

    var tags: [Tag] { details.tags ?? [] }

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
  let line: Line<R>
  let player: Player?

  /// Return what writes a Summary that is asked for now, if there is anything.
  let writer: @MainActor () -> (any SummaryWriter)?

  /// The order of all that are waiting, here and in the other stores that go by it.
  let order: Turns

  /// Return what the player knows a Recording by.
  private let playable: (UUID) -> PlayableRecording

  /// Return the words that help the Transcription of a Recording that begins now.
  @ObservationIgnored var words: @MainActor (UUID) -> [String] = { _ in [] }

  /// Called when a Transcript or a Summary was saved, or another Transcript is shown, which
  /// changes what is to be found.
  @ObservationIgnored var onNewText: (() -> Void)?

  /// What the Line was asked to do for each Recording, until it ends.
  @ObservationIgnored private var transcriptions: [UUID: UnderwayTranscription] = [:]

  /// The Transcription of each Recording that has one in the Line for another Transcript beside
  /// the one it has, or in place of it, until it ends.
  @ObservationIgnored private var otherTranscriptions: [UUID: Transcription] = [:]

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
    for record in records where record.details.speakers == .detecting {
      // Unless it was over, and only that was not written any more.
      moveSpeakers(of: record.id, to: hasWantedLabelling(record.id) ? .done : .interrupted)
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

  /// Make a `change` to the Tags of every Recording that is `concerned`, going by its id and its
  /// Tags, on disk and then in memory, one after another until one cannot be written.
  func changeTags(
    where concerned: (UUID, [Tag]) -> Bool, _ change: (inout [Tag]) -> Void
  ) throws {
    for record in records where concerned(record.id, record.tags) {
      var tags = record.tags
      change(&tags)
      try self.change(record.id) { $0.tags = tags.sorted() }
    }
  }

  /// Show the Tags of every Recording in order and as they are spelled in `list`, which has them
  /// all. What is on disk stays.
  func spellTags(asIn list: TagList) {
    for record in records {
      guard let tags = record.details.tags else { continue }
      let spelled = tags.compactMap { list[$0.id]?.tag }.sorted()
      if spelled != tags { changeInMemory(record.id) { $0.tags = spelled } }
    }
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
    savedTranscript(of: id)?.transcript
  }

  /// Read that Transcript with the model that made it.
  private func savedTranscript(of id: UUID) -> (transcript: Transcript, model: ModelID)? {
    let saved = files.savedTranscript(
      of: id, preferring: record(id)?.details.shownModel ?? line.model)
    transcriptModels[id] = saved?.model
    return saved
  }

  /// Show the Transcript that `model` made of the Recording `id` from now on, if there is one,
  /// with the Speakers that are shown now.
  func show(_ model: ModelID, in id: UUID) {
    guard record(id)?.details.state == .finished,
      files.versions(of: id).contains(where: { $0.model == model }),
      let transcript = files.transcript(of: id, preferring: model)
    else { return }
    carryLabelling(of: id, to: model)
    transcriptModels[id] = model
    changeForNow(id) {
      $0.shownModel = model
      $0.openingLine = transcript.openingLine
    }
    onNewText?()
  }

  /// Give the Transcript that `model` made of the Recording `id` the Labelling of the one that is
  /// shown, if there is any, since who speaks when is the same whatever the text is.
  ///
  /// The one that is shown was the last to be looked at and changed, so its Labelling is the one to
  /// go by, whatever the other has.
  private func carryLabelling(of id: UUID, to model: ModelID) {
    guard transcriptModel(of: id) != model, let labelling = labelling(of: id) else { return }
    // Without room for it that Transcript is shown as it was before.
    try? files.write(labelling, ofTranscriptBy: model, of: id)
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

  /// Whether that Transcript has a Labelling by the speaker models there are now, as was asked
  /// for. With a number of Speakers, one that can't have any is the one from before.
  private func hasWantedLabelling(_ id: UUID) -> Bool {
    guard let models = line.speakerModels, let labelling = labelling(of: id) else { return false }
    let wantsLimit = record(id)?.details.options.speakerLimit != nil
    return labelling.models == models && (labelling.canLimitSpeakers || !wantsLimit)
  }

  /// Make a `change` to what the person says of the Speakers in `labelling`, in the Recording
  /// `id`, and return its Labelling as it is now.
  ///
  /// It is `nil` if `labelling`, which the person was looking at, is not what was heard any more.
  /// Nothing is changed then, since the same voice may be somebody else by now.
  ///
  /// - Throws: When it could not be written. Nothing has changed then.
  func change(
    _ labelling: Labelling, of id: UUID, _ change: (inout Labelling) -> Void
  ) throws -> Labelling? {
    guard
      let transcriptModel = transcriptModel(of: id), let saved = self.labelling(of: id)
    else { throw NoLabelling() }
    guard saved.isSameDetection(as: labelling) else { return nil }
    var changed = saved
    change(&changed)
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
    transcriptModels[id] = nil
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
        anotherTranscription: former.anotherTranscription,
        anotherTranscriptCount: former.anotherTranscriptCount))
    let transcription = other.transcriptions[id]
    // Another one is made only of what has a Transcript with nothing going on about its Speakers,
    // so there are never both.
    let otherTranscription = other.otherTranscriptions[id]
    // The Line was given the audio where it was, and opens it when its turn comes, and once
    // more to detect Speakers. Every later try is given the one that is here.
    let otherFiles = other.files
    if let transcription {
      // It may be another choice than the one it was shared with.
      transcription.speakers.isOn = details.options.detectsSpeakers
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

  /// Start the Transcription of the Recording `id`, which was not started yet, at the end of the
  /// Line, with these `options` and `tags`.
  func start(_ id: UUID, options: TranscriptionOptions, tags: [Tag]) {
    guard record(id)?.details.state == .notStarted else { return }
    changeInMemory(id) {
      $0.options = options
      $0.tags = tags
    }
    move(id, to: .waiting, turn: order.last)
    order.joinLine()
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
  /// What it is asked for is kept, so that it is still waiting after a restart. Without a `limit`
  /// it is for as many Speakers as were asked for before.
  func detectSpeakers(of id: UUID, atMost limit: Int? = nil) {
    changeInMemory(id) {
      $0.options.detectsSpeakers = true
      $0.options.speakerLimit = limit ?? $0.options.speakerLimit
    }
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
    var known = record.hasTranscript ? savedTranscript(of: id) : nil
    if known?.transcript.hasWordTimes == false { known = nil }
    let work = line.transcribe(
      audio, position, for: .screen, with: known?.model, speakers: speakers,
      knowing: known?.transcript, helpedBy: { self.words(id) })
    follow(
      UnderwayTranscription(work: work, speakers: speakers, savesTranscript: known == nil), of: id)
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
        guard self.keep(transcript, of: transcription, in: id, detectingSpeakers: true) else {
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
      self.ended(id, as: ending, transcription)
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
  private func ended(
    _ id: UUID, as ending: TranscriptionEnding, _ transcription: Transcription
  ) {
    guard let underway = transcriptions.removeValue(forKey: id) else { return }
    // With a Transcript, only the Speakers are at stake.
    let hasText = record(id)?.hasTranscript == true
    switch ending {
    case .finished(let transcribed):
      guard
        !underway.savesTranscript
          || keep(transcribed.transcript, of: transcription, in: id, detectingSpeakers: false)
      else { return fail(id) }
      switch transcribed.speakers {
      case .found(let labelling):
        // Not for the one it was made with, if the person chose to see another meanwhile.
        let isSaved =
          transcriptModel(of: id).map {
            (try? keep(labelling, ofTranscriptBy: $0, of: id)) != nil
          } ?? false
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

  /// Save `transcript`, which came of `transcription`, as that of the Recording `id`, which is
  /// finished then, and return whether that could be done. With `detectingSpeakers` its Speakers
  /// are detected from now on.
  ///
  /// A Transcript that it has already is replaced, but not by one in which no words were
  /// recognized. When this returns false it is as it was.
  private func keep(
    _ transcript: Transcript, of transcription: Transcription, in id: UUID,
    detectingSpeakers: Bool
  ) -> Bool {
    if record(id)?.hasTranscript == true, transcript.segments.isEmpty { return false }
    guard (try? keep(transcript, of: transcription, in: id)) != nil else { return false }
    changeInMemory(id) { $0.speakers = detectingSpeakers ? .detecting : nil }
    move(id, to: .finished)
    onNewText?()
    return true
  }

  /// Save `transcript`, which came of `transcription`, as one of the Recording `id`. It is
  /// shown from now on, once the details are written.
  private func keep(
    _ transcript: Transcript, of transcription: Transcription, in id: UUID
  ) throws {
    try files.write(
      transcript, by: transcription.model,
      in: transcription.timeTaken.map { $0 / .seconds(1) }, of: id)
    transcriptModels[id] = transcription.model
    revisions[id, default: TextRevisions()].transcript += 1
    changeInMemory(id) {
      $0.openingLine = transcript.openingLine
      $0.shownModel = transcription.model
    }
  }

  /// Save `labelling` for the Transcript that `transcriptModel` made of the Recording `id`, which
  /// is the one that is shown, in place of what the same speaker models heard before.
  ///
  /// The names given to that, its Merges and the number of Speakers stay if the same was heard, as
  /// when the app was closed right after it was saved. Otherwise a voice may be somebody else now,
  /// and a wrong name or Merge is worse than none.
  ///
  /// If a number of Speakers was asked for, it applies from the start. The names go from the
  /// Speakers that were shown until now to whoever says most of the same, and the Merges are gone,
  /// as with every change of the number.
  private func keep(
    _ labelling: Labelling, ofTranscriptBy transcriptModel: ModelID, of id: UUID
  ) throws {
    var labelling = labelling
    let former = files.labelling(by: labelling.models, ofTranscriptBy: transcriptModel, of: id)
    let same = former.flatMap { $0.heardTheSame(as: labelling) ? $0 : nil }
    if same?.canLimitSpeakers == true { return }
    if let limit = record(id)?.details.options.speakerLimit {
      if let shown = self.labelling(of: id) { labelling.takeNames(from: shown) }
      labelling.limitSpeakers(to: limit)
    } else if let same {
      // It is from before it was kept what each voice sounds like, which is known now.
      labelling = Labelling(
        models: labelling.models, turns: labelling.turns, names: same.names,
        merges: same.merges, stretches: labelling.stretches)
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

  // MARK: - Another Transcript

  /// Transcribe the Recording `id`, which has a Transcript, again with `model`, next in turn. What
  /// comes of it takes the place of the Transcript by that model, if there is one.
  ///
  /// Nothing happens if another is on its way, or while its Speakers are being detected or are to
  /// be. What is on disk changes only once the new one is there.
  func transcribe(_ id: UUID, with model: ModelID) {
    guard let record = record(id), record.hasTranscript, !record.isUnderway,
      otherTranscriptions[id] == nil, let audio = audio(of: id)
    else { return }
    update(id) { $0.anotherTranscription = .waiting }
    let work = line.transcribe(
      audio, .next, for: .screen, with: model, helpedBy: { self.words(id) })
    followOther(work, of: id)
  }

  /// Stop transcribing the Recording `id` again, or skip its turn.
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

  /// Save what came of the `transcription` for another Transcript of the Recording `id`, with the
  /// Speakers that are known, and return what there is to say of it from now on.
  private func outcome(
    of ending: TranscriptionEnding, _ transcription: Transcription, in id: UUID
  ) -> AnotherTranscription {
    switch ending {
    case .cancelled: return .none
    case .failed(let failure): return .failed(failure)
    case .finished(let transcribed):
      guard record(id) != nil else { return .none }
      let former = files.savedTranscript(of: id, preferring: transcription.model)
      if transcribed.transcript.segments.isEmpty, let former, former.model == transcription.model,
        !former.transcript.segments.isEmpty
      {
        return .failed(.nothingHeard)
      }
      do {
        carryLabelling(of: id, to: transcription.model)
        try keep(transcribed.transcript, of: transcription, in: id)
        changeForNow(id) { _ in }
        update(id) { $0.anotherTranscriptCount += 1 }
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
  /// It is made from the text as it is shown now: with its Speakers, by the names and Merges they
  /// have, or without them if they are hidden. What is changed about them later does not reach it.
  ///
  /// Nothing happens if there is no speech to summarize or nothing to write with, or if a
  /// Summary of it is being made already.
  func summarize(_ id: UUID, description: String?) {
    guard summaries[id] == nil, let record = record(id),
      record.details.state == .finished, record.openingLine != nil,
      let writer = writer(), let transcript = transcript(of: id)
    else { return }
    let labelling = record.details.options.includesSpeakers ? labelling(of: id) : nil
    let request = SummaryRequest(
      summarizing: transcript.lines(labelledBy: labelling), by: writer.templates.summary,
      description: description)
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
