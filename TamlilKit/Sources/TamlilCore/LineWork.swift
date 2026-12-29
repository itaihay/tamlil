import Foundation

/// Say how one piece of the work in the Line ended.
public enum LineEnding<Product: Sendable, Failure: LineFailure>: Sendable {
  case finished(Product)

  /// Whoever asked for it no longer wants it.
  case cancelled

  case failed(Failure)

  var isFinished: Bool {
    if case .finished = self { true } else { false }
  }
}

extension LineEnding: Equatable where Product: Equatable, Failure: Equatable {}

/// Why a piece of work in the Line did not come to its end.
public protocol LineFailure: Error {
  /// The system ended the background task that kept it going.
  static var interrupted: Self { get }
}

/// How far a piece of work in the Line has got.
public protocol LineUpdate: Sendable {
  /// How much of it is done, from 0 to 1.
  var fraction: Double { get }
}

/// Tell how far a piece of work in the Line is, from wherever it is done.
struct LineReporter<Update: LineUpdate>: Sendable {
  /// An update, and who waits until it was passed on, if anybody does.
  fileprivate typealias Report = (update: Update, taken: CheckedContinuation<Bool, Never>?)

  fileprivate let reports: AsyncStream<Report>.Continuation

  /// Pass on `update` when the main actor gets to it, unless there is a later one by then.
  func callAsFunction(_ update: Update) { reports.yield((update, nil)) }

  /// Pass on `update`, and return once whoever follows the work has done with it what there is to
  /// do, such as saving what it brings. It returns whether the work is still wanted then.
  ///
  /// Nothing else may be reported until this returns, which would take the place of it.
  func callAndWait(_ update: Update) async -> Bool {
    await withCheckedContinuation { reports.yield((update, $0)) }
  }
}

/// One Transcription, which `Line.transcribe(_:_:for:)` returns.
public typealias Transcription = LineWork<Transcribed, TranscriptionUpdate, TranscriptionFailure>

public typealias TranscriptionEnding = LineEnding<Transcribed, TranscriptionFailure>

/// One Summary being made, which `Line.summarize(_:with:_:for:)` returns. It ends with the
/// text of the Summary.
public typealias SummaryWork = LineWork<String, SummaryUpdate, SummaryFailure>

/// Follow one piece of work that the Line was asked for, and cancel it.
///
/// The Line returns it at once, whether or not its turn has come.
@MainActor
public final class LineWork<
  Product: Sendable, Update: LineUpdate, Failure: LineFailure
> {
  public typealias Ending = LineEnding<Product, Failure>

  /// How far it has got, with the text so far. It finishes when the work ends, and is for
  /// one follower.
  ///
  /// On a screen only the latest update counts, so a follower that falls behind
  /// skips the others. A shortcut gets every one, because each is a sign of life
  /// to the system (ADR 0001).
  public nonisolated let updates: AsyncStream<Update>

  /// Called when its turn has come, before anything is done. It may still be cancelled
  /// then, and nothing is.
  ///
  /// Set it as soon as the Line has returned the work. The same goes for `onWait`,
  /// `onUpdate` and `onEnd`.
  public var onStart: (@MainActor () -> Void)?

  /// Called with each update that `updates` gives. Unlike that it can pass from one follower
  /// to another, by being set again.
  public var onUpdate: (@MainActor (Update) -> Void)?

  /// Called once with its ending, before the background task is let go. What has
  /// to be on disk should be written here, because the system may suspend the app
  /// right after.
  public var onEnd: (@MainActor (Ending) -> Void)?

  /// Called while it waits, with `waited`, each time the work that has its turn gets
  /// further.
  ///
  /// It is for a shortcut, which has to give signs of life then too, when nothing of its
  /// own gets further (ADR 0001).
  public var onWait: (@MainActor (Double) -> Void)?

  /// How much of the whole, from 0 to 1, its wait has taken up so far. It never goes back,
  /// and stays at 0 if nothing was ahead of it. The `fraction` of its updates is of what is
  /// left after that.
  public private(set) var waited = 0.0

  /// How much it had `waited` when the work that has its turn began.
  private var waitedBefore = 0.0

  let audience: LineAudience

  /// The model that does it.
  let model: ModelID

  /// How long it has been since its turn came, or how long it took once it has ended. It is
  /// `nil` before its turn.
  var timeTaken: Duration? {
    beginning.map { $0.duration(to: completion ?? .now) }
  }

  private var beginning: ContinuousClock.Instant?
  private var completion: ContinuousClock.Instant?

  /// Its part in the shared background task, if there is one.
  var member: ContinuedWork.Member?

  /// What does the work, once its turn has come.
  private var task: Task<Product, any Error>?

  private let reports: AsyncStream<Update>.Continuation
  private var result: Ending?
  private var awaiting: [CheckedContinuation<Ending, Never>] = []

  init(for audience: LineAudience, by model: ModelID) {
    self.audience = audience
    self.model = model
    (updates, reports) = AsyncStream.makeStream(bufferingPolicy: audience.buffering())
  }

  /// How it ended, once it has.
  ///
  /// Cancelling a task that awaits this cancels the work.
  public var ending: Ending {
    get async {
      await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
          if let result {
            continuation.resume(returning: result)
          } else {
            awaiting.append(continuation)
          }
        }
      } onCancel: {
        Task { @MainActor in cancel() }
      }
    }
  }

  /// End it as cancelled, at once, or leave it as it is if it has ended.
  ///
  /// If it is running, the next in the Line starts as soon as the engine has let go of it:
  /// for a Transcription, when the Block in hand is done, or the Stretch in hand if Speakers are
  /// being detected.
  public func cancel() {
    end(.cancelled)
  }

  var hasEnded: Bool { result != nil }

  /// Record that the turn of another piece of work begins, while this one waits.
  func waitBehindAnother() { waitedBefore = waited }

  /// Record that the work that has its turn is `fraction` done, from 0 to 1, while this one
  /// waits.
  ///
  /// However much goes ahead of it, each piece takes up a quarter of what is left, since how
  /// many there will be is not known, nor how long any of them takes.
  func wait(behind fraction: Double) {
    guard !hasEnded else { return }
    waited = max(waited, waitedBefore + (1 - waitedBefore) * 0.25 * min(fraction, 1))
    onWait?(waited)
  }

  /// Do the work as `body` does it, unless it was cancelled while it waited, and return
  /// when the engine is free again.
  ///
  /// `body` is given what to tell each update, which it may do from anywhere. If it
  /// throws, the work ends with what `failure` makes of the error, unless it was cancelled.
  /// `advanced` is told how much of it is done, from 0 to 1, with each update. The background task
  /// is told as well when nothing has got further for as long as `silence`, since the system would
  /// end it.
  func run(
    failure: (any Error) -> Failure, advanced: (Double) -> Void, within silence: Duration,
    _ body:
      @escaping @Sendable (_ report: LineReporter<Update>) async throws -> Product
  ) async {
    guard !hasEnded else { return }
    beginning = .now
    onStart?()
    guard !hasEnded else { return }

    // The engine never waits for the main actor to take an update.
    let (updates, reports) = AsyncStream.makeStream(
      of: LineReporter<Update>.Report.self, bufferingPolicy: audience.buffering())
    let task = Task.detached {
      defer { reports.finish() }
      return try await body(LineReporter(reports: reports))
    }
    self.task = task
    let signs = SignsOfLife(reporting: { [weak self] in self?.member?.report($0) }, within: silence)
    let quiet = Task { await signs.breakSilences() }
    defer { quiet.cancel() }
    for await (update, taken) in updates {
      deliver(update)
      signs.record(update.fraction)
      taken?.resume(returning: !hasEnded)
      advanced(update.fraction)
    }

    do {
      end(.finished(try await task.value))
    } catch is CancellationError {
      end(.cancelled)
    } catch {
      end(.failed(failure(error)))
    }
  }

  /// Pass `update` on to whoever follows it.
  private func deliver(_ update: Update) {
    guard !hasEnded else { return }
    reports.yield(update)
    onUpdate?(update)
  }

  /// End it as interrupted if it is running. One that is waiting has lost
  /// nothing.
  func interrupt() {
    if task != nil { end(.failed(.interrupted)) }
  }

  /// End it as `ending`, stopping what is left of its work. Only the first call
  /// counts.
  func end(_ ending: Ending) {
    guard !hasEnded else { return }
    result = ending
    completion = .now
    task?.cancel()
    reports.finish()
    let tell = onEnd
    // They usually hold on to whoever holds on to this.
    onStart = nil
    onWait = nil
    onUpdate = nil
    onEnd = nil
    tell?(ending)
    member?.end(finished: ending.isFinished)
    for continuation in awaiting { continuation.resume(returning: ending) }
    awaiting = []
  }
}
