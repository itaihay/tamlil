import Foundation
import TamlilCore
import os

/// Stand in for the language model: note every request, and answer each with the
/// same scripted text.
final class FakeWriter: SummaryWriter, Sendable {
  /// The scripted failure of a request.
  struct Failure: Error {}

  let model: ModelID
  let templates: SummaryTemplates

  /// What it writes, or `nil` for it to fail instead.
  let script: String?

  /// What it fails with if it writes nothing.
  let failure: any Error & Sendable

  /// What it says about how far it is, one after another, before it is held.
  let updates: [WriterUpdate]

  /// The most words of a text it can read at once.
  let capacity: Int

  /// What it notes of a part of a text.
  let note: @Sendable (String) -> String

  /// Yield each time a request is being held.
  let held: AsyncStream<Void>

  private let announceHeld: AsyncStream<Void>.Continuation
  private let holds: Bool

  /// What lets each request that was held carry on, in order.
  private let gates = OSAllocatedUnfairLock<[AsyncStream<Void>.Continuation]>(initialState: [])
  private let cancelled = OSAllocatedUnfairLock<Int>(initialState: 0)
  private let released = OSAllocatedUnfairLock<Int>(initialState: 0)
  private let noted = OSAllocatedUnfairLock<[SummaryRequest]>(initialState: [])

  /// Create a writer that will write `script` by `templates`, having reported `updates`,
  /// and `note` of each part of a text that has more than `capacity` words.
  ///
  /// With `holding`, each request stalls once those are reported, until
  /// `letThrough()` or the cancellation of the task that made it.
  init(
    writing script: String?, failing failure: any Error & Sendable = Failure(),
    model commit: String = "1",
    reporting updates: [WriterUpdate] = [],
    by templates: SummaryTemplates = .standard, capacity: Int = .max,
    noting note: @escaping @Sendable (String) -> String = { $0 }, holding: Bool = false
  ) {
    self.script = script
    self.failure = failure
    self.templates = templates
    self.updates = updates
    self.capacity = capacity
    self.note = note
    model = ModelID(repository: "owner/writer", commit: commit, variant: "q4")
    (held, announceHeld) = AsyncStream.makeStream()
    holds = holding
  }

  func canRead(_ request: SummaryRequest) -> Bool {
    request.text.split(whereSeparator: \.isWhitespace).count <= capacity
  }

  func write(
    _ request: SummaryRequest, following report: @escaping @Sendable (WriterUpdate) -> Void
  ) async throws -> String {
    noted.withLock { $0.append(request) }
    for update in updates { report(update) }
    if holds {
      let (gate, open) = AsyncStream.makeStream(of: Void.self)
      gates.withLock { $0.append(open) }
      announceHeld.yield()
      for await _ in gate { break }
      if Task.isCancelled {
        cancelled.withLock { $0 += 1 }
        throw CancellationError()
      }
    }
    guard let script else { throw failure }
    return request.template == templates.summary ? script : note(request.text)
  }

  func release() { released.withLock { $0 += 1 } }

  /// How often it was told to let go of its model.
  var releases: Int { released.withLock { $0 } }

  /// Let the request that was held last carry on.
  func letThrough() { gates.withLock { $0.last }?.yield() }

  /// How many requests were cancelled while they were held.
  var cancellations: Int { cancelled.withLock { $0 } }

  /// Every request made so far, in order.
  var requests: [SummaryRequest] { noted.withLock { $0 } }
}
