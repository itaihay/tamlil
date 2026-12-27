import Observation

/// Make and hold the Summary of a Recording that is not in the Library, for as long as its
/// Transcript is held (ADR 0003). Nothing of it is on disk.
///
/// `SharedRecordings.summary(of:with:by:)` returns it.
@MainActor
@Observable
public final class UnsavedSummary {
  /// The Summary, once there is one.
  public private(set) var summary: Summary?

  /// What is being done about it.
  public private(set) var stage = SummaryStage.idle

  /// Whether there is a Summary, or one is still to come without the person doing anything
  /// more.
  public var isMadeOrUnderway: Bool { summary != nil || stage.isUnderway }

  /// The new Entry it went into when the Recording was saved, which is the one to show and
  /// change it from then on.
  public private(set) var entry: Entry.ID?

  /// What is being made in the Line, with what it was asked for.
  @ObservationIgnored private(set) var making: (work: SummaryWork, request: SummaryRequest)?

  /// The model it is written with.
  let model: ModelID

  private let transcript: Transcript
  private let ask: @MainActor (SummaryRequest) -> SummaryWork

  /// Hold no Summary yet of `transcript`. `ask` puts the making of one in the Line.
  init(
    of transcript: Transcript, by model: ModelID,
    ask: @escaping @MainActor (SummaryRequest) -> SummaryWork
  ) {
    self.transcript = transcript
    self.model = model
    self.ask = ask
  }

  /// Make a Summary of the Transcript, as `Library.summarize(_:description:)` does of that of
  /// an Entry. The one there is stays until the new one is finished.
  public func summarize(description: String?) {
    guard making == nil else { return }
    let request = SummaryRequest(summarizing: transcript, description: description)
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

  /// Stop making it, or skip its turn. What an Entry has taken over goes on.
  public func cancel() { making?.work.cancel() }

  /// Let go of what is being made, which the new Entry `id` has taken over with the rest.
  func handOver(to id: Entry.ID) {
    entry = id
    making = nil
    stage = .idle
  }
}
