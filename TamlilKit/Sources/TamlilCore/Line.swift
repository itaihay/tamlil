import Foundation
import Observation
import os

/// Say where in the Line a piece of work goes.
public enum LinePosition: Sendable {
  case atEnd

  /// Ahead of all that is waiting, also of what was put here before.
  case next
}

/// Say who a piece of work is for.
public enum LineAudience: Sendable {
  /// A person looking at a screen, who sees the text as it comes and may leave the app
  /// meanwhile, so it needs the shared background task.
  case screen

  /// A shortcut, which wants only the progress. It has its own means of running in
  /// the background, and is merely counted in the shared task's progress.
  case shortcut

  func buffering<Update>() -> AsyncStream<Update>.Continuation.BufferingPolicy {
    switch self {
    case .screen: .bufferingNewest(1)
    case .shortcut: .unbounded
    }
  }
}

/// Do the heavy work of the process, one piece at a time, whoever asked for it: every
/// Transcription, every Summary that is made, and the writing of Tags' words in Hebrew letters.
///
/// It loads the speech model when there is something to transcribe, decides whose
/// turn is next, and keeps the app going in the background while something on a screen
/// needs it.
///
/// Make only one for the process, since two know nothing of each other.
@MainActor
@Observable
public final class Line<R: Recognizer & Sendable> {
  /// A piece of work that is waiting, with what it is to be made of.
  private enum Item {
    /// `knowing` is its Transcript, if only its Speakers are to be detected. `helpedBy` is asked
    /// for the words that help it once its turn has come.
    case transcription(
      Transcription, of: URL, knowing: Transcript?, speakers: SpeakerRequest,
      helpedBy: @MainActor () -> [String])
    case summary(SummaryWork, of: SummaryRequest, by: any SummaryWriter)

    @MainActor var hasEnded: Bool {
      switch self {
      case .transcription(let work, _, _, _, _): work.hasEnded
      case .summary(let work, _, _): work.hasEnded
      }
    }

    /// The model that does it or, where only Speakers are detected, that made the text.
    @MainActor var model: ModelID {
      switch self {
      case .transcription(let work, _, _, _, _): work.model
      case .summary(let work, _, _): work.model
      }
    }

    /// The model it is written with, if it is a Summary.
    @MainActor var writingModel: ModelID? {
      if case .summary = self { model } else { nil }
    }

    /// Whether Speakers are to be detected in it.
    var detectsSpeakers: Bool {
      switch self {
      case .transcription(_, _, _, let speakers, _): speakers.isOn
      case .summary: false
      }
    }

    /// Whether there is text to be recognized in it.
    var needsSpeechModel: Bool {
      switch self {
      case .transcription(_, _, let transcript, _, _): transcript == nil
      case .summary: false
      }
    }

    @MainActor func waitBehindAnother() {
      switch self {
      case .transcription(let work, _, _, _, _): work.waitBehindAnother()
      case .summary(let work, _, _): work.waitBehindAnother()
      }
    }

    @MainActor func wait(behind fraction: Double) {
      switch self {
      case .transcription(let work, _, _, _, _): work.wait(behind: fraction)
      case .summary(let work, _, _): work.wait(behind: fraction)
      }
    }
  }

  /// A word of a Tag that is to be written in Hebrew letters, which nobody sees being done.
  private struct Spelling {
    let request: SummaryRequest
    let writer: any SummaryWriter
    let done: @MainActor (Result<String, any Error>) -> Void
  }

  @ObservationIgnored private let currentModel: @MainActor () -> ModelID
  @ObservationIgnored private let makeTranscriber:
    @MainActor (ModelID) async throws -> Transcriber<R>
  @ObservationIgnored private let speakerEngine: (any SpeakerEngine)?
  @ObservationIgnored private let stretchLength: TimeInterval
  @ObservationIgnored private let longestSilence: Duration
  @ObservationIgnored private let continued: ContinuedWork?

  /// What has yet to have its turn, in order, among it any that was cancelled since.
  private var waiting: [Item] = []

  /// What an engine is at work on, if only on the last bit of it because it was cancelled.
  private var running: Item?

  /// The words that have their turn once nothing else is waiting, in order.
  private var spellings: [Spelling] = []

  /// The writing of the one that has its turn, and the model that does it.
  private var runningSpelling: (model: ModelID, task: Task<String, any Error>)?

  /// Whether the speaker models may be in memory: Speakers were detected, and they were not let go
  /// of since.
  @ObservationIgnored private let holdsSpeakerModels = OSAllocatedUnfairLock(initialState: false)

  /// The task that works through the Line, while there is anything in it.
  @ObservationIgnored private var worker: Task<Void, Never>?

  /// Create a Line in which nothing is waiting.
  ///
  /// `model` returns the speech model that a Transcription asked for now is made with, unless
  /// it is asked for with another. `transcriber` is asked for the transcriber over a model
  /// when there is something to transcribe with it, and may take its time, since it stands for
  /// loading the model. It is let go of before another model is loaded, Speakers are detected or
  /// a Summary is written, and when nothing is left to do, so that a large one does not stay in
  /// memory.
  ///
  /// If `transcriber` throws, every Transcription in the Line that is to be made with that
  /// model fails, and it is asked again for whatever comes after. `scheduler` is where
  /// background tasks come from. `speakers` detects Speakers, and loads its models only for a
  /// Transcription that is to do that. Without it, each of those ends with its text alone. It
  /// searches Stretches of `stretchLength` seconds. The background task goes without a report no
  /// longer than `longestSilence`, or than the system is thought to bear if that is left out.
  public init(
    scheduler: (any BackgroundTaskScheduler)? = nil,
    speakers: (any SpeakerEngine)? = nil, stretchLength: TimeInterval = Stretch.length,
    longestSilence: Duration? = nil, model: @escaping @MainActor () -> ModelID,
    transcriber: @escaping @MainActor (ModelID) async throws -> Transcriber<R>
  ) {
    currentModel = model
    makeTranscriber = transcriber
    speakerEngine = speakers
    self.stretchLength = stretchLength
    self.longestSilence = longestSilence ?? SignsOfLife.longestSilence
    continued = scheduler.map { ContinuedWork(scheduler: $0) }
  }

  /// The speech model that a Transcription asked for now is made with.
  var model: ModelID { currentModel() }

  /// How many pieces of work are waiting or running, whoever asked for them. Each counts as soon
  /// as it was asked for. Spellings do not, since nothing waits for them.
  public var underwayCount: Int {
    waiting.count { !$0.hasEnded } + runningCount
  }

  private var runningCount: Int { running.map { !$0.hasEnded } == true ? 1 : 0 }

  /// How many pieces of work have their turn before `transcription`, which is none once its own
  /// has come.
  func aheadCount(of transcription: Transcription) -> Int {
    let index = waiting.firstIndex { item in
      if case .transcription(let work, _, _, _, _) = item { work === transcription } else { false }
    }
    guard let index else { return 0 }
    return waiting[..<index].count { !$0.hasEnded } + runningCount
  }

  /// Whether a Summary is being made with `model`, or is waiting to be, or a spelling is. One that
  /// was cancelled counts until the model has stopped.
  public func isWriting(with model: ModelID) -> Bool {
    running?.writingModel == model || runningSpelling?.model == model
      || spellings.contains { $0.writer.model == model }
      || waiting.contains { !$0.hasEnded && $0.writingModel == model }
  }

  /// Whether a Recording is being transcribed with `model`, or is waiting to be. One that was
  /// cancelled counts until the model has stopped. One whose Speakers alone are detected does not.
  public func isTranscribing(with model: ModelID) -> Bool {
    let items = [running].compactMap(\.self) + waiting.filter { !$0.hasEnded }
    return items.contains { $0.needsSpeechModel && $0.model == model }
  }

  /// The models that Speakers are detected with, if any can be.
  var speakerModels: SpeakerModels? { speakerEngine?.models }

  /// Put a Transcription of `recording` in the Line, and return it at once. It is made with
  /// `model` or, without one, with the one that is chosen now, also if that changes while it
  /// waits.
  ///
  /// If `speakers` asks for it by the time the text is there, its Speakers are detected next, in
  /// the same turn. Every update has the Transcript from then on.
  ///
  /// With `transcript`, which `model` made of the Recording before and which has the times of its
  /// words, no text is recognized, and detecting the Speakers is all there is to it.
  ///
  /// `words` is asked for the words that help it when it begins, and not before, for those that are
  /// chosen while it waits to count.
  ///
  /// Call it from the foreground if it is for a screen, because the system accepts
  /// no request for a background task otherwise. No update of one for a shortcut carries
  /// any text.
  public func transcribe(
    _ recording: URL, _ position: LinePosition, for audience: LineAudience,
    with model: ModelID? = nil, speakers: SpeakerRequest = SpeakerRequest(),
    knowing transcript: Transcript? = nil,
    helpedBy words: @escaping @MainActor () -> [String] = { [] }
  ) -> Transcription {
    let work = Transcription(for: audience, by: model ?? currentModel())
    put(
      .transcription(
        work, of: recording, knowing: transcript, speakers: speakers, helpedBy: words), position)
    carry(work)
    return work
  }

  /// Put the making of a Summary in the Line, and return it at once. `writer` writes what
  /// `request` asks for.
  ///
  /// Call it from the foreground if it is for a screen, as `transcribe(_:_:for:)`.
  public func summarize(
    _ request: SummaryRequest, with writer: any SummaryWriter, _ position: LinePosition,
    for audience: LineAudience
  ) -> SummaryWork {
    let work = SummaryWork(for: audience, by: writer.model)
    put(.summary(work, of: request, by: writer), position)
    carry(work)
    return work
  }

  /// Have `writer` answer `request`, which asks how a word is spelled, once nothing else is in the
  /// Line, and tell `done` what came of it.
  ///
  /// Whatever is put in the Line meanwhile goes first. One that is being written makes way for it at
  /// once, and is begun again afterwards. It has no part in the background task. If one fails, all
  /// that are waiting fail with it, since what is wrong is with the model and not with a word.
  func spell(
    _ request: SummaryRequest, with writer: any SummaryWriter,
    then done: @escaping @MainActor (Result<String, any Error>) -> Void
  ) {
    spellings.append(Spelling(request: request, writer: writer, done: done))
    startWorking()
  }

  /// Ask for the background task again if work is left without one, because the system
  /// refused it or ended it.
  ///
  /// Call it whenever the app comes to the foreground.
  public func returnedToForeground() {
    continued?.returnedToForeground()
  }

  private func put(_ item: Item, _ position: LinePosition) {
    switch position {
    case .atEnd: waiting.append(item)
    case .next: waiting.insert(item, at: 0)
    }
    runningSpelling?.task.cancel()
    startWorking()
  }

  private func startWorking() {
    if worker == nil { worker = Task { await workThrough() } }
  }

  /// Give `work` its part in the shared background task.
  private func carry<Product, Update, Failure>(_ work: LineWork<Product, Update, Failure>) {
    switch work.audience {
    case .screen:
      work.member = continued?.add { [weak work] _ in work?.interrupt() }
    case .shortcut:
      work.member = continued?.follow()
    }
  }

  /// Do what is in the Line until nothing is left.
  private func workThrough() async {
    defer { worker = nil }
    let loaded = LoadedTranscriber<R>()
    while true {
      guard let first = waiting.first else {
        guard !spellings.isEmpty else { return }
        loaded.letGo()
        await writeNextSpelling()
        continue
      }
      if case .transcription(let work, _, _, _, _) = first, first.needsSpeechModel,
        loaded.model != work.model, !work.hasEnded
      {
        // Let go first, or both would be in memory.
        loaded.letGo()
        // It stays in the Line meanwhile, and another may be put before it.
        do {
          loaded.hold(try await makeTranscriber(work.model), of: work.model)
        } catch {
          failTranscriptions(by: work.model, as: error as? TranscriptionFailure)
          await releaseSpeakerModels()
        }
        continue
      }
      waiting.removeFirst()
      running = first
      for item in waiting { item.waitBehindAnother() }
      switch first {
      case .transcription(let work, let recording, let transcript, let speakers, let words):
        await run(
          work, of: recording, knowing: transcript, speakers: speakers, helpedBy: words(),
          with: loaded)
        await releaseSpeakerModels()
      case .summary(let work, let request, let writer):
        loaded.letGo()
        await work.run(
          failure: { $0 as? SummaryFailure ?? .notWritten }, advanced: tellWaiting,
          within: longestSilence
        ) { report in
          try await writer.summary(for: request, following: { report($0) })
        }
        // Loading it takes a while, so it is kept for a Summary that is next.
        if !isNextWritten(with: writer.model) { await writer.release() }
      }
      running = nil
    }
  }

  /// Write the spelling whose turn it is, unless something else is put in the Line meanwhile. It is
  /// then the next again.
  private func writeNextSpelling() async {
    let spelling = spellings.removeFirst()
    let (request, writer) = (spelling.request, spelling.writer)
    let task = Task.detached { try await writer.write(request) { _ in } }
    runningSpelling = (writer.model, task)
    let result = await task.result
    runningSpelling = nil
    switch result {
    case .success: spelling.done(result)
    case .failure where task.isCancelled: spellings.insert(spelling, at: 0)
    case .failure:
      let failed = [spelling] + spellings
      spellings = []
      for spelling in failed { spelling.done(result) }
    }
    if !isNextWritten(with: writer.model) { await writer.release() }
  }

  /// Whether what has its turn next is a Summary by `model`, or a spelling.
  private func isNextWritten(with model: ModelID) -> Bool {
    if let next = waiting.first(where: { !$0.hasEnded }) { return next.writingModel == model }
    return spellings.first?.writer.model == model
  }

  /// Let go of the speaker models if they are in memory, unless what has its turn next is a
  /// Transcription with Speaker Detection. They are kept for that, as the model of a Summary is.
  private func releaseSpeakerModels() async {
    if waiting.first(where: { !$0.hasEnded })?.detectsSpeakers == true { return }
    let isHolding = holdsSpeakerModels.withLock { isHolding in
      defer { isHolding = false }
      return isHolding
    }
    if isHolding { await speakerEngine?.release() }
  }

  /// Tell everything that is waiting that what is running is `fraction` done.
  private func tellWaiting(_ fraction: Double) {
    for item in waiting { item.wait(behind: fraction) }
  }

  /// End every Transcription in the Line that has text to recognize with `model`, which could not
  /// be loaded, with the `failure` that says so.
  private func failTranscriptions(by model: ModelID, as failure: TranscriptionFailure?) {
    var failed: [Transcription] = []
    waiting.removeAll { item in
      guard item.needsSpeechModel, case .transcription(let work, _, _, _, _) = item,
        work.model == model
      else { return false }
      failed.append(work)
      return true
    }
    for work in failed { work.end(.failed(failure ?? .modelUnavailable)) }
  }

  /// Recognize the text of `recording`, helped by `words`, unless that is `known`, and then
  /// detect its Speakers, if `speakers` asks for that. Only for text there has to be a transcriber
  /// in `loaded`. The speech model is let go of before Speakers are detected, since a large one
  /// leaves too little memory.
  private func run(
    _ work: Transcription, of recording: URL, knowing known: Transcript?,
    speakers: SpeakerRequest, helpedBy words: [String], with loaded: LoadedTranscriber<R>
  ) async {
    let audience = work.audience
    let detector = SpeakerDetector(engine: speakerEngine, stretchLength: stretchLength)
    let holdsSpeakerModels = holdsSpeakerModels
    await work.run(
      failure: { $0 as? TranscriptionFailure ?? .unreadableRecording }, advanced: tellWaiting,
      within: longestSilence
    ) { report in
      let progress = OSAllocatedUnfairLock(initialState: CombinedProgress(hasText: known != nil))
      /// Report that `fraction` of the text is there, which is `text` so far.
      @Sendable func reportText(_ fraction: Double, _ text: LiveText) {
        let detects = speakers.isOn
        let whole = progress.withLock { $0.advance(text: fraction, detects: detects) }
        report(TranscriptionUpdate(fraction: whole, text: text))
      }

      let transcript: Transcript
      if let known {
        transcript = known
      } else {
        guard let transcriber = loaded.transcriber else {
          throw TranscriptionFailure.modelUnavailable
        }
        switch audience {
        case .screen:
          transcript = try await transcriber.transcribe(
            recording, helpedBy: words,
            following: { update in reportText(update.fraction, update.text) })
        case .shortcut:
          transcript = try await transcriber.transcribe(
            recording, helpedBy: words, progress: { reportText($0, LiveText()) })
        }
      }
      guard speakers.isOn, !transcript.segments.isEmpty else { return Transcribed(transcript) }

      /// Return the update that says that `fraction` of the Speaker Detection is done.
      @Sendable func detection(_ fraction: Double) -> TranscriptionUpdate {
        let whole = progress.withLock {
          $0.advance(text: 1, detection: fraction, detects: true)
        }
        return TranscriptionUpdate(fraction: whole, text: LiveText(), transcript: transcript)
      }
      // The engine may bring down the app, so it begins only once the text is saved, and not at all
      // if that could not be done.
      guard await report.callAndWait(detection(0)) else { throw CancellationError() }
      loaded.letGo()
      holdsSpeakerModels.withLock { $0 = true }
      do {
        return Transcribed(
          transcript,
          speakers: .found(
            try await detector.labelling(of: recording) { report(detection($0)) }))
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        return Transcribed(transcript, speakers: .failed)
      }
    }
  }
}

/// Hold the transcriber over the one speech model that is loaded, for whoever is done with it to
/// let it go, on whatever thread that is.
private final class LoadedTranscriber<R: Recognizer & Sendable>: Sendable {
  private let held = OSAllocatedUnfairLock<(model: ModelID, transcriber: Transcriber<R>)?>(
    initialState: nil)

  /// The model it is over, if there is one.
  var model: ModelID? { held.withLock { $0?.model } }

  var transcriber: Transcriber<R>? { held.withLock { $0?.transcriber } }

  func hold(_ transcriber: Transcriber<R>, of model: ModelID) {
    held.withLock { $0 = (model, transcriber) }
  }

  func letGo() { held.withLock { $0 = nil } }
}
