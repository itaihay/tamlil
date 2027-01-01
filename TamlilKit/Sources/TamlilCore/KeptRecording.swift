import Foundation

/// What a list and a page show of a Recording that Tamlil keeps, whether it is in an Entry or
/// an Unsaved Recording.
public protocol KeptRecording: Identifiable, Sendable where ID == UUID {
  var name: String { get }

  /// When it was added or, if it was shared and is not saved, when it arrived.
  var dateAdded: Date { get }

  /// How long it is in seconds, or `nil` if that is not known.
  var length: TimeInterval? { get }

  /// The first words of its Transcript, more than fit on one line of a list, or `nil`
  /// while it has none or when nothing was said in it.
  var openingLine: String? { get }

  var state: Entry.State { get }

  /// Where Speaker Detection stands once there is a Transcript, or `nil` if that was not to be
  /// followed by any.
  var speakers: SpeakerState? { get }

  /// How much of its Transcription is done, from 0 to 1, with Speaker Detection if that is a part
  /// of it. It means something only while `isRunning`.
  var progress: Double { get }

  /// The text recognized so far, which is empty unless the state is `transcribing`.
  var liveText: LiveText { get }

  /// What was chosen for its Transcription and its Transcript, which means nothing before that is
  /// started.
  var options: TranscriptionOptions { get }

  /// Whether it has a Summary, which `RecordingKeeper.summary(of:)` reads.
  var hasSummary: Bool { get }

  /// What is being done about its Summary, apart from where its Transcription stands.
  var summaryStage: SummaryStage { get }

  /// The speech model whose Transcript is shown, or `nil` if that was not kept, as in one from
  /// before there were several.
  var shownModel: ModelID? { get }

  /// What is being done about another Transcript of it, once it has one.
  var anotherTranscription: AnotherTranscription { get }

  /// How often another Transcript of it was saved since the app was opened. One by the same
  /// model takes the place of the one before, and nothing else here tells of that.
  var anotherTranscriptCount: Int { get }

  /// The Tags the person put on it, in order.
  var tags: [Tag] { get }

  /// What its page says in place of a Transcript, or `nil` once there is one.
  var standing: Standing? { get }

  /// Whether its Transcription ended without a Transcript, and so can be
  /// tried again.
  var canBeTriedAgain: Bool { get }
}

extension KeptRecording {
  /// The words for where its Transcription stands, or its Speaker Detection once there is a
  /// Transcript, or `nil` when both are over, which is nothing to look at.
  public var stateText: String? {
    if state == .finished, isRunning { return "Detecting speakers \(progressText)" }
    if isWaiting { return "Waiting" }
    return switch state {
    case .notStarted: "Not started"
    case .waiting: "Waiting"
    case .transcribing: "Running \(progressText)"
    case .finished: nil
    case .failed: "Failed"
    case .cancelled: "Cancelled"
    case .interrupted: "Interrupted"
    }
  }

  /// The words for what is being done about its Summary or why it did not come about, or `nil`
  /// when there is nothing to say. The person knows of one that they cancelled.
  public var summaryText: String? {
    switch summaryStage {
    case .waiting: "Waiting to be summarized"
    case .making(let update): "Summarizing \(percentageText(update.fraction))"
    case .ended(.interrupted): "Summary interrupted"
    case .ended(.notWritten), .ended(.notSaved), .ended(.noText), .ended(.modelMissing),
      .ended(.modelNotLoaded):
      "Summary failed"
    case .idle, .ended(.cancelled): nil
    }
  }

  /// The words for what is being done about another Transcript of it or why that did not come
  /// about, or `nil` when there is nothing to say.
  public var anotherTranscriptionText: String? {
    switch anotherTranscription {
    case .none: nil
    case .waiting: "Waiting to be transcribed again"
    case .running(let fraction): "Transcribing again \(percentageText(fraction))"
    case .failed(.interrupted): "Transcribing again was interrupted"
    case .failed: "Transcribing again failed"
    }
  }

  /// When it was added and, if that is known, how long it is, with `folderName` if that is to
  /// be said too. `now` decides what today is.
  public func addedText(in folderName: String? = nil, now: Date) -> String {
    TamlilCore.addedText(dateAdded, length: length, folderName: folderName, now: now)
  }

  /// Its `progress` as a percentage.
  public var progressText: String { percentageText(progress) }

  /// Whether its Transcription or its Speaker Detection is still to come or still running, and
  /// will end without the person doing anything more.
  public var isUnderway: Bool { state.isUnderway || speakers?.isUnderway == true }

  /// Whether its turn in the Line has come and is not over: its text is being recognized, or its
  /// Speakers are being detected.
  public var isRunning: Bool { state == .transcribing || speakers == .detecting }

  /// Whether its turn in the Line has yet to come, for its text or for its Speakers.
  public var isWaiting: Bool { state == .waiting || speakers == .waiting }

  /// Whether a Summary can be made of it: it has a Transcript, with speech in it.
  public var canBeSummarized: Bool { state == .finished && openingLine != nil }
}

/// Whoever keeps Recordings, the Library or `UnsavedRecordings`, and does for each what its
/// page asks.
@MainActor
public protocol RecordingKeeper: AnyObject {
  /// Return where the audio of the Recording `id` is, or `nil` if it is not kept here.
  func audio(of id: UUID) -> URL?

  /// Read the Transcript of the Recording `id`, or return `nil` if it has none that
  /// can be read.
  func transcript(of id: UUID) -> Transcript?

  /// Return the Transcripts there are of the Recording `id`, one for each speech model that
  /// it was transcribed with.
  func versions(of id: UUID) -> [TranscriptVersion]

  /// Show the Transcript that `model` made of the Recording `id` from now on, if there is one.
  func show(_ model: ModelID, in id: UUID)

  /// Transcribe the Recording `id`, which has a Transcript, again with `model`, next in
  /// turn, helped by the words of its Tags. The new Transcript is shown once it is there, in
  /// place of any that `model` made before, and until then nothing changes.
  func transcribe(_ id: UUID, with model: ModelID)

  /// Stop transcribing the Recording `id` again, or skip its turn.
  func cancelAnotherTranscription(of id: UUID)

  /// Read the Labelling of the Transcript that `transcript(of:)` reads, or return `nil` if its
  /// Speakers were not detected.
  func labelling(of id: UUID) -> Labelling?

  /// Call the Speaker who is `voice` in `labelling` by this `name` on every line of the Recording
  /// `id`, or by their number again if it is blank, and return the Labelling as it is now.
  ///
  /// It is `nil`, and nothing has changed, if Speakers were detected again since `labelling` was
  /// read, since that voice may be somebody else by now.
  ///
  /// - Throws: When it could not be saved. Nothing has changed then.
  @discardableResult
  func nameSpeaker(
    _ voice: Int, as name: String, in labelling: Labelling, of id: UUID
  ) throws -> Labelling?

  /// Take the Speakers `one` and `other` of `labelling` for the same person on every line of the
  /// Recording `id`, and return the Labelling as it is now, or `nil` as `nameSpeaker` does.
  ///
  /// - Throws: When it could not be saved. Nothing has changed then.
  @discardableResult
  func mergeSpeakers(
    _ one: Speaker, _ other: Speaker, in labelling: Labelling, of id: UUID
  ) throws -> Labelling?

  /// Take `voice` of `labelling` out of its Merge, for it to be the Speaker it was before, and
  /// return the Labelling of the Recording `id` as it is now, or `nil` as `nameSpeaker` does.
  ///
  /// - Throws: When it could not be saved. Nothing has changed then.
  @discardableResult
  func separateSpeaker(_ voice: Int, in labelling: Labelling, of id: UUID) throws -> Labelling?

  /// Take the voices of `labelling` for `limit` Speakers at most, or for as many as Automatic
  /// found if it is `nil`, on every line of the Recording `id`. Return its Labelling as it is now,
  /// or `nil` as `nameSpeaker` does.
  ///
  /// Nothing is detected again. Nothing changes where `Labelling.canLimitSpeakers` is false.
  ///
  /// - Throws: When it could not be saved. Nothing has changed then.
  @discardableResult
  func limitSpeakers(
    to limit: Int?, in labelling: Labelling, of id: UUID
  ) throws -> Labelling?

  /// Show the Transcript of the Recording `id` with or without timestamps from now on.
  func includeTimestamps(_ included: Bool, in id: UUID)

  /// Show the Transcript of the Recording `id` with or without its Speakers from now on.
  func includeSpeakers(_ included: Bool, in id: UUID)

  /// Stop the Transcription of the Recording `id`, or skip its turn. If its text is there, only
  /// its Speaker Detection stops.
  func cancel(_ id: UUID)

  /// Start the Transcription of the Recording `id`, at the end of the Line, with these `options`,
  /// and have `tags` be all the Tags it has. Nothing happens if it was started before.
  ///
  /// Call it from the foreground, for it to go on in the background.
  func start(_ id: UUID, options: TranscriptionOptions, tags: Set<Tag.ID>)

  /// Transcribe the Recording `id` again, next in turn, if its Transcription ended without a
  /// Transcript.
  func tryAgain(_ id: UUID)

  /// Read the Summary of the Recording `id`, or return `nil` if it has none that can be read.
  func summary(of id: UUID) -> Summary?

  /// Make a Summary of the Recording `id` from its Transcript, helped by what the person
  /// wrote of it in `description`, if anything.
  ///
  /// It says who said what if the Speakers are shown, by the names they have now.
  func summarize(_ id: UUID, description: String?)

  /// Stop making the Summary of the Recording `id`, or skip its turn.
  func cancelSummary(_ id: UUID)
}
