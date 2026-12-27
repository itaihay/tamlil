import SwiftUI
import Testing
import UIKit

@testable import Tamlil
import TamlilCore

/// Temporary: draw the trial screen for the pull request.
@MainActor @Suite struct TrialScreenshots {
  @Test func draw() async throws {
    try FileManager.default.createDirectory(
      at: TrialModel.folder, withIntermediateDirectories: true)
    let file = TrialModel.folder.appending(path: "runs.json")
    var runs: [TrialRun] = []
    for (model, outcome, seconds) in [
      (TrialModel.e2b, TrialRun.Outcome.finished, 41.0), (.e4b, .finished, 74), (.e4b, .running, 12),
    ] {
      var run = TrialRun(
        model: model, recording: "Weekly meeting", words: 2_140, length: 960,
        hasDescription: false, context: 8192, mapsFile: true)
      run.outcome = outcome
      run.seconds = seconds
      run.memory = MemoryPeak(
        footprint: model == .e4b ? 4_710_000_000 : 2_900_000_000, resident: 5_120_000_000,
        leastLeft: 1_330_000_000)
      run.tally.texts = 1
      run.summary = "## תקציר\nשיחה על הטיול של סוף השבוע."
      runs.append(run)
    }
    try JSONEncoder().encode(runs).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let scene = try #require(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.rootViewController = UIHostingController(
      rootView: SummaryTrialScreen(library: SharedLibrary.library).tint(Theme.blue))
    window.makeKeyAndVisible()
    try await Task.sleep(for: .seconds(2))
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    try image.pngData()?.write(to: URL(filePath: "/tmp/trial.png"))
  }
}
