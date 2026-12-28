import Foundation
import os

import TamlilCore

/// Stand in for the speaker models: hear scripted voices in every Recording, and note what was
/// asked.
final class FakeSpeakers: SpeakerEngine, Sendable {
  struct Failure: Error {}

  /// What was asked of it, in order. A search is told by the level of the samples.
  enum Request: Equatable {
    case search(Float)
    case release
  }

  let models: SpeakerModels

  private let turns: [SpeakerTurn]
  private let reports: [Double]
  private let fails: Bool
  private let isHeld: Bool
  private let onSearch: @Sendable () -> Void
  private let gate = DispatchSemaphore(value: 0)
  private let noted = OSAllocatedUnfairLock<[Request]>(initialState: [])

  /// Hear `turns` in every Recording, or fail to if it `fails`, after saying that it is as far as
  /// each of `reports`. With `holding`, each search stalls after that until `letThrough()`.
  /// `onSearch` is called as each search begins, away from the main actor.
  init(
    hearing turns: [SpeakerTurn] = [], models commit: String = "1",
    reporting reports: [Double] = [],
    failing fails: Bool = false, holding isHeld: Bool = false,
    onSearch: @escaping @Sendable () -> Void = {}
  ) {
    self.turns = turns
    self.reports = reports
    self.fails = fails
    self.isHeld = isHeld
    self.onSearch = onSearch
    models = SpeakerModels(
      segmentation: ModelID(repository: "owner/turns", commit: commit, variant: "int8"),
      embedding: ModelID(repository: "owner/voices", commit: commit, variant: "resnet"))
  }

  var requests: [Request] { noted.withLock { $0 } }

  /// The level of each Recording that was searched, in order.
  var searches: [Float] {
    requests.compactMap { if case .search(let level) = $0 { level } else { nil } }
  }

  /// Let one search that is held carry on.
  func letThrough() { gate.signal() }

  func voices(
    in stretch: [Float], reporting report: @escaping @Sendable (Double) -> Void
  ) async throws -> StretchVoices {
    noted.withLock { $0.append(.search(stretch.first ?? 0)) }
    onSearch()
    for fraction in reports { report(fraction) }
    if isHeld { hold() }
    if fails { throw Failure() }
    let count = (turns.map(\.voice).max() ?? -1) + 1
    return StretchVoices(turns: turns, embeddings: Array(repeating: [1], count: count))
  }

  func release() async { noted.withLock { $0.append(.release) } }

  /// Stall the calling thread, as the engine does while it works.
  private func hold() { gate.wait() }
}
