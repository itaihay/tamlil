import Foundation
import Observation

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
/// Transcription, and every Summary that is made.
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
    case transcription(Transcription, of: URL)
    case summary(SummaryWork, of: SummaryRequest, by: any SummaryWriter)

    @MainActor var hasEnded: Bool {
      switch self {
      case .transcription(let work, _): work.hasEnded
      case .summary(let work, _, _): work.hasEnded
      }
    }

    /// The model it is written with, if it is a Summary.
    var writingModel: ModelID? {
      switch self {
      case .transcription: nil
      case .summary(_, _, let writer): writer.model
      }
    }

    @MainActor func waitBehindAnother() {
      switch self {
      case .transcription(let work, _): work.waitBehindAnother()
      case .summary(let work, _, _): work.waitBehindAnother()
      }
    }

    @MainActor func wait(behind fraction: Double) {
      switch self {
      case .transcription(let work, _): work.wait(behind: fraction)
      case .summary(let work, _, _): work.wait(behind: fraction)
      }
    }
  }

  @ObservationIgnored private let makeTranscriber: @MainActor () async throws -> Transcriber<R>
  @ObservationIgnored private let continued: ContinuedWork?

  /// What has yet to have its turn, in order, among it any that was cancelled since.
  private var waiting: [Item] = []

  /// What an engine is at work on, if only on the last bit of it because it was cancelled.
  private var running: Item?

  /// The task that works through the Line, while there is anything in it.
  @ObservationIgnored private var worker: Task<Void, Never>?

  /// Create a Line in which nothing is waiting.
  ///
  /// `transcriber` is asked for the transcriber when there is something to
  /// transcribe, and may take its time, since it stands for loading the speech
  /// model. If it throws, every Transcription in the Line fails, and it is asked again for
  /// whatever comes after. `scheduler` is where background tasks come from.
  public init(
    scheduler: (any BackgroundTaskScheduler)? = nil,
    transcriber: @escaping @MainActor () async throws -> Transcriber<R>
  ) {
    makeTranscriber = transcriber
    continued = scheduler.map { ContinuedWork(scheduler: $0) }
  }

  /// How many pieces of work are waiting or running, whoever asked for them. Each counts as soon
  /// as it was asked for.
  public var underwayCount: Int {
    waiting.count { !$0.hasEnded } + runningCount
  }

  private var runningCount: Int { running.map { !$0.hasEnded } == true ? 1 : 0 }

  /// How many pieces of work have their turn before `transcription`, which is none once its own
  /// has come.
  func aheadCount(of transcription: Transcription) -> Int {
    let index = waiting.firstIndex { item in
      if case .transcription(let work, _) = item { work === transcription } else { false }
    }
    guard let index else { return 0 }
    return waiting[..<index].count { !$0.hasEnded } + runningCount
  }

  /// Whether a Summary is being made with `model`, or is waiting to be. One that was
  /// cancelled counts until the model has stopped.
  public func isWriting(with model: ModelID) -> Bool {
    running?.writingModel == model
      || waiting.contains { !$0.hasEnded && $0.writingModel == model }
  }

  /// Put a Transcription of `recording` in the Line, and return it at once.
  ///
  /// Call it from the foreground if it is for a screen, because the system accepts
  /// no request for a background task otherwise. No update of one for a shortcut carries
  /// any text.
  public func transcribe(
    _ recording: URL, _ position: LinePosition, for audience: LineAudience
  ) -> Transcription {
    let work = Transcription(for: audience)
    put(.transcription(work, of: recording), position)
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
    let work = SummaryWork(for: audience)
    put(.summary(work, of: request, by: writer), position)
    carry(work)
    return work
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
    var transcriber: Transcriber<R>?
    while let first = waiting.first {
      if case .transcription(let work, _) = first, transcriber == nil, !work.hasEnded {
        // It stays in the Line meanwhile, and another may be put before it.
        transcriber = try? await makeTranscriber()
        if transcriber == nil { failTranscriptions() }
        continue
      }
      waiting.removeFirst()
      running = first
      for item in waiting { item.waitBehindAnother() }
      switch first {
      case .transcription(let work, let recording):
        if let transcriber { await run(work, of: recording, with: transcriber) }
      case .summary(let work, let request, let writer):
        await work.run(
          failure: { $0 as? SummaryFailure ?? .notWritten }, advanced: tellWaiting
        ) { report in
          try await writer.summary(for: request, following: report)
        }
        // Loading it takes a while, so it is kept for a Summary that is next.
        if !isNextWritten(with: writer.model) { await writer.release() }
      }
      running = nil
    }
  }

  /// Whether what has its turn next is a Summary by `model`.
  private func isNextWritten(with model: ModelID) -> Bool {
    waiting.first { !$0.hasEnded }?.writingModel == model
  }

  /// Tell everything that is waiting that what is running is `fraction` done.
  private func tellWaiting(_ fraction: Double) {
    for item in waiting { item.wait(behind: fraction) }
  }

  /// End every Transcription in the Line, for want of a speech model.
  private func failTranscriptions() {
    var failed: [Transcription] = []
    waiting.removeAll { item in
      guard case .transcription(let work, _) = item else { return false }
      failed.append(work)
      return true
    }
    for work in failed { work.end(.failed(.modelUnavailable)) }
  }

  private func run(
    _ work: Transcription, of recording: URL, with transcriber: Transcriber<R>
  ) async {
    let audience = work.audience
    await work.run(
      failure: { _ in .unreadableRecording }, advanced: tellWaiting
    ) { report in
      switch audience {
      case .screen:
        return try await transcriber.transcribe(recording, following: report)
      case .shortcut:
        return try await transcriber.transcribe(recording) { fraction in
          report(TranscriptionUpdate(fraction: fraction, text: LiveText()))
        }
      }
    }
  }
}
