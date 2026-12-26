import Foundation
import Observation

/// Make and hold the Summary of a Recording that is not in the Library, for as long as its
/// Transcript is held (ADR 0003).
///
/// `Library.save(_:with:summary:options:)` takes it into the new Entry, even while it is
/// being made. Whoever lets go of the Recording without saving it calls `cancel()`.
@MainActor
@Observable
public final class UnsavedSummary {
  /// The Summary, once there is one.
  public private(set) var summary: Summary?

  /// What is being done about it. Once it is an Entry's, this no longer changes.
  public private(set) var stage = SummaryStage.idle

  /// What is being made in the Line, with what it was asked for.
  @ObservationIgnored private(set) var making: (work: SummaryWork, request: SummaryRequest)?

  private let transcript: Transcript
  private let ask: @MainActor (SummaryRequest) -> SummaryWork
  private let model: ModelID

  init(
    of transcript: Transcript, by model: ModelID,
    ask: @escaping @MainActor (SummaryRequest) -> SummaryWork
  ) {
    self.transcript = transcript
    self.model = model
    self.ask = ask
  }

  /// Make a Summary of the Transcript, as `Library.summarize(_:description:)` does of that of
  /// an Entry.
  public func summarize(description: String?) {
    guard making == nil else { return }
    let request = SummaryRequest(
      summarizing: transcript.text(includingTimestamps: false), description: description)
    let work = ask(request)
    making = (work, request)
    stage = .waiting
    work.onStart = { self.stage = .making(SummaryUpdate(fraction: 0)) }
    work.onUpdate = { self.stage = .making($0) }
    work.onEnd = { ending in
      self.making = nil
      switch Summary.made(by: self.model, for: request, ending: ending) {
      case .success(let summary):
        self.summary = summary
        self.stage = .idle
      case .failure(let failure): self.stage = .ended(failure)
      }
    }
  }

  /// Stop making it, or skip its turn, if it is not an Entry's by now.
  public func cancel() { making?.work.cancel() }

  /// Let go of what is being made, which an Entry has taken over.
  func handOver() { making = nil }
}
