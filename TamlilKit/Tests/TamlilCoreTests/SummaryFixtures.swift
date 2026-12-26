import Foundation
import os

import TamlilCore

/// Stand in for the language model: note every request, and answer each with the
/// same scripted text.
final class FakeWriter: SummaryWriter, Sendable {
  /// The scripted failure of a request.
  struct Failure: Error {}

  let model: ModelID

  /// What it writes, or `nil` for it to fail instead.
  let script: String?

  /// Which fractions it says it has read of the text, one after another.
  let fractions: [Double]

  /// Yield each time a request is being held.
  let held: AsyncStream<Void>

  private let announceHeld: AsyncStream<Void>.Continuation
  private let holds: Bool

  /// What lets each request that was held carry on, in order.
  private let gates = OSAllocatedUnfairLock<[AsyncStream<Void>.Continuation]>(initialState: [])
  private let cancelled = OSAllocatedUnfairLock<Int>(initialState: 0)
  private let noted = OSAllocatedUnfairLock<[SummaryRequest]>(initialState: [])

  /// Create a writer that will write `script`, having read `fractions` of the text.
  ///
  /// With `holding`, each request stalls once those are reported, until
  /// `letThrough()` or the cancellation of the task that made it.
  init(
    writing script: String?, model commit: String = "1", reading fractions: [Double] = [],
    holding: Bool = false
  ) {
    self.script = script
    self.fractions = fractions
    model = ModelID(repository: "owner/writer", commit: commit, variant: "q4")
    (held, announceHeld) = AsyncStream.makeStream()
    holds = holding
  }

  func write(
    _ request: SummaryRequest, reading report: @Sendable (Double) -> Void
  ) async throws -> String {
    noted.withLock { $0.append(request) }
    for fraction in fractions { report(fraction) }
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
    guard let script else { throw Failure() }
    return script
  }

  /// Let the request that was held last carry on.
  func letThrough() { gates.withLock { $0.last }?.yield() }

  /// How many requests were cancelled while they were held.
  var cancellations: Int { cancelled.withLock { $0 } }

  /// Every request made so far, in order.
  var requests: [SummaryRequest] { noted.withLock { $0 } }
}
