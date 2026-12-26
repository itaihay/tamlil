import Foundation
import Observation

/// Say where in the Line a Transcription goes.
public enum LinePosition: Sendable {
  case atEnd

  /// Ahead of all that are waiting, also of those that were put here before.
  case next
}

/// Say who a Transcription is for.
public enum TranscriptionAudience: Sendable {
  /// A person looking at a screen, who sees the text as it is recognized and may
  /// leave the app meanwhile, so it needs the shared background task.
  case screen

  /// A shortcut, which wants only the progress. It has its own means of running in
  /// the background, and is merely counted in the shared task's progress.
  case shortcut

  var buffering: AsyncStream<TranscriptionUpdate>.Continuation.BufferingPolicy {
    switch self {
    case .screen: .bufferingNewest(1)
    case .shortcut: .unbounded
    }
  }
}

/// Run every Transcription of the process, one at a time, whoever asked for it.
///
/// It loads the speech model when there is something to transcribe, decides whose
/// turn is next, and keeps the app going in the background while a Transcription
/// on a screen needs it.
///
/// Make only one for the process, since two know nothing of each other.
@MainActor
@Observable
public final class Line<R: Recognizer & Sendable> {
  @ObservationIgnored private let transcriber: @MainActor () async throws -> Transcriber<R>
  @ObservationIgnored private let continued: ContinuedTranscriptions?

  /// Those whose turn has yet to come, in order, among them any that were
  /// cancelled since.
  private var waiting: [Transcription] = []

  /// The one the transcriber is at work on, if only on its last Block because it was
  /// cancelled.
  private var running: Transcription?

  /// The task that works through the Line, while there is anything in it.
  @ObservationIgnored private var worker: Task<Void, Never>?

  /// Create a Line in which nothing is waiting.
  ///
  /// `transcriber` is asked for the transcriber when there is something to
  /// transcribe, and may take its time, since it stands for loading the speech
  /// model. If it throws, everything in the Line fails, and it is asked again for
  /// whatever comes after. `scheduler` is where background tasks come from.
  public init(
    scheduler: (any BackgroundTaskScheduler)? = nil,
    transcriber: @escaping @MainActor () async throws -> Transcriber<R>
  ) {
    self.transcriber = transcriber
    continued = scheduler.map { ContinuedTranscriptions(scheduler: $0) }
  }

  /// Whether anything is waiting or running, which is true as soon as
  /// `transcribe(_:_:for:)` has returned.
  public var isBusy: Bool { running != nil || waiting.contains { !$0.hasEnded } }

  /// How many Transcriptions are waiting or running, whoever asked for them.
  public var underwayCount: Int {
    waiting.count { !$0.hasEnded } + (running.map { !$0.hasEnded } == true ? 1 : 0)
  }

  /// Put a Transcription of `recording` in the Line, and return it at once.
  ///
  /// Call it from the foreground if it is for a screen, because the system accepts
  /// no request for a background task otherwise.
  public func transcribe(
    _ recording: URL, _ position: LinePosition, for audience: TranscriptionAudience
  ) -> Transcription {
    let transcription = Transcription(of: recording, for: audience)
    switch audience {
    case .screen:
      transcription.member = continued?.add { [weak transcription] _ in
        transcription?.interrupt()
      }
    case .shortcut:
      transcription.member = continued?.follow()
    }
    switch position {
    case .atEnd: waiting.append(transcription)
    case .next: waiting.insert(transcription, at: 0)
    }
    if worker == nil { worker = Task { await work() } }
    return transcription
  }

  /// Ask for the background task again if Transcriptions are left without one,
  /// because the system refused it or ended it.
  ///
  /// Call it whenever the app comes to the foreground.
  public func returnedToForeground() {
    continued?.returnedToForeground()
  }

  /// Run what is in the Line until nothing is left.
  private func work() async {
    let transcriber = try? await transcriber()
    if let transcriber {
      while !waiting.isEmpty { await run(waiting.removeFirst(), with: transcriber) }
    }
    // Before anyone is told, so that whatever they ask for next is taken up.
    worker = nil
    let left = waiting
    waiting = []
    for transcription in left { transcription.end(.failed(.modelUnavailable)) }
  }

  /// Run one Transcription, unless it was cancelled while it waited, and return
  /// when the transcriber is free again.
  private func run(_ transcription: Transcription, with transcriber: Transcriber<R>) async {
    guard !transcription.hasEnded else { return }
    running = transcription
    defer { running = nil }
    transcription.onStart?()
    guard !transcription.hasEnded else { return }

    let (recording, audience) = (transcription.recording, transcription.audience)
    // The recognizer never waits for the main actor to take an update.
    let (updates, reports) = AsyncStream.makeStream(
      of: TranscriptionUpdate.self, bufferingPolicy: audience.buffering)
    let work = Task {
      defer { reports.finish() }
      switch audience {
      case .screen:
        return try await transcriber.transcribe(recording, following: { reports.yield($0) })
      case .shortcut:
        return try await transcriber.transcribe(recording) { fraction in
          reports.yield(TranscriptionUpdate(fraction: fraction, text: LiveText()))
        }
      }
    }
    transcription.work = work
    for await update in updates { transcription.deliver(update) }

    do {
      transcription.end(.finished(try await work.value))
    } catch is CancellationError {
      transcription.end(.cancelled)
    } catch {
      transcription.end(.failed(.unreadableRecording))
    }
  }
}
