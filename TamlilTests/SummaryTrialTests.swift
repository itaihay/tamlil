import Foundation
import SwiftUI
import Testing
import UIKit

@testable import Tamlil
import TamlilCore
import TamlilEngine

/// Specify what the trial of summary models (#92) needs, short of a model.
@MainActor
@Suite(.serialized) struct SummaryTrialTests {
  /// Guard that llama.cpp is in the app and answers, which a build alone does not prove.
  @Test func saysThatAModelIsMissing() async throws {
    let writer = LlamaWriter(
      model: TrialModel.e2b.modelID, file: URL.temporaryDirectory.appending(path: "none.gguf"))
    let request = SummaryRequest(text: "שלום", template: .current)
    await #expect(throws: LlamaWriter.EngineError.notLoaded) {
      try await writer.write(request) { _ in }
    }
    #expect(await writer.tally.problem == .notLoaded)
  }

  /// Guard that a run that was cut off by iOS closing the app is told from one that failed.
  @Test func keepsARunThatNeverEnded() throws {
    let run = Self.run(.e4b, outcome: .running)
    let read = try JSONDecoder().decode(TrialRun.self, from: JSONEncoder().encode(run))
    #expect(read.outcomeText == "Tamlil was closed before it finished")
  }

  /// Guard that what is copied for the ticket holds nothing private.
  @Test func leavesNamesAndTextsOutOfTheTable() {
    let run = Self.run(.e4b, outcome: .finished)
    #expect(!run.row.contains(run.recording))
    #expect(!run.row.contains(run.summary))
    #expect(run.row.contains("4.71 GB"))
  }

  @Test func measuresTheMemoryOfTheApp() {
    var peak = MemoryPeak()
    peak.look()
    #expect(peak.footprint > 0)
    #expect(peak.resident > 0)
  }

  private static func run(_ model: TrialModel, outcome: TrialRun.Outcome) -> TrialRun {
    var run = TrialRun(
      model: model, recording: "Weekly meeting", words: 2_140, length: 960, hasDescription: false,
      context: 8192, mapsFile: true)
    run.outcome = outcome
    run.seconds = 74
    run.memory = MemoryPeak(
      footprint: 4_710_000_000, resident: 5_120_000_000, leastLeft: 1_330_000_000)
    run.tally.texts = 1
    run.summary = "## תקציר\nשיחה על הטיול של סוף השבוע."
    return run
  }
}
