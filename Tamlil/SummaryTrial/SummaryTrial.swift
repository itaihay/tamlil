import Foundation
import Observation
import TamlilCore
import TamlilEngine
import UIKit

/// Try the summary models on Transcripts of the Library, and measure them (#92). Nothing in
/// the Library is changed.
@MainActor
@Observable
final class SummaryTrial {
  /// Kept for as long as the app runs, so that closing the screen stops nothing.
  static let shared = SummaryTrial()

  /// What was tried, newest first. It outlasts the app.
  private(set) var runs: [TrialRun]

  /// How far the one that is being made is, or `nil` if none is.
  private(set) var update: SummaryUpdate?

  @ObservationIgnored private var work: SummaryWork?

  /// The run that is being measured, shared by what follows it and what measures it.
  @MainActor
  private final class Current {
    var run: TrialRun

    /// When its turn in the Line came.
    var start = ContinuousClock.now

    init(_ run: TrialRun) { self.run = run }
  }

  private static let file = TrialModel.folder.appending(path: "runs.json")

  private init() {
    let saved = try? JSONDecoder().decode([TrialRun].self, from: Data(contentsOf: Self.file))
    runs = saved ?? []
  }

  /// All that was measured as a table in Markdown, without names or texts.
  var table: String {
    var system = utsname()
    uname(&system)
    let phone = withUnsafeBytes(of: system.machine) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    let memory = gigabytes(ProcessInfo.processInfo.physicalMemory)
    return """
      \(phone), iOS \(UIDevice.current.systemVersion), \(memory) of memory

      \(TrialRun.tableHead)
      \(runs.reversed().map(\.row).joined(separator: "\n"))
      """
  }

  /// Summarize `transcript`, the one of `entry`, with `model`.
  func start(
    _ model: TrialModel, on transcript: Transcript, of entry: Entry, description: String,
    settings: LlamaWriter.Settings
  ) {
    guard update == nil else { return }
    let text = transcript.text(includingTimestamps: false)
    let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
    let run = TrialRun(
      model: model, recording: entry.name, words: text.split(whereSeparator: \.isWhitespace).count,
      length: entry.length, hasDescription: !description.isEmpty, context: settings.context,
      mapsFile: settings.mapsFile)
    let current = Current(run)
    let writer = LlamaWriter(model: model.modelID, file: model.file, settings: settings)
    let request = SummaryRequest(
      text: text, template: .current, description: description.isEmpty ? nil : description)

    // Through the Line, as in the app, so that the speech model is not at work meanwhile.
    let work = SharedLine.line.summarize(request, with: writer, .atEnd, for: .screen)
    work.onStart = { current.start = .now }
    self.work = work
    update = SummaryUpdate(fraction: 0)
    UIApplication.shared.isIdleTimerDisabled = true
    Task {
      // Saved before anything is loaded, and every second, for something to be left if iOS
      // closes the app.
      keep(current.run)
      let watch = Task {
        var looks = 0
        while !Task.isCancelled {
          current.run.memory.look()
          current.run.seconds = current.start.duration(to: .now) / .seconds(1)
          looks += 1
          if looks.isMultiple(of: 10) { keep(current.run) }
          try? await Task.sleep(for: .milliseconds(100))
        }
      }
      for await latest in work.updates { update = latest }
      let ending = await work.ending
      current.run.seconds = current.start.duration(to: .now) / .seconds(1)
      watch.cancel()
      await watch.value

      switch ending {
      case .finished(let summary):
        current.run.outcome = .finished
        current.run.summary = summary
      case .cancelled: current.run.outcome = .cancelled
      case .failed: current.run.outcome = .failed
      }
      current.run.tally = await writer.tally
      let heat = ProcessInfo.processInfo.thermalState
      current.run.isPhoneHot = heat == .serious || heat == .critical
      await writer.release()
      keep(current.run)
      self.work = nil
      update = nil
      UIApplication.shared.isIdleTimerDisabled = false
    }
  }

  func cancel() { work?.cancel() }

  func delete(at offsets: IndexSet) {
    runs.remove(atOffsets: offsets)
    save()
  }

  /// Keep `run` in place of what was known of it before.
  private func keep(_ run: TrialRun) {
    if let index = runs.firstIndex(where: { $0.id == run.id }) {
      runs[index] = run
    } else {
      runs.insert(run, at: 0)
    }
    save()
  }

  private func save() {
    try? FileManager.default.createDirectory(
      at: TrialModel.folder, withIntermediateDirectories: true)
    try? JSONEncoder().encode(runs).write(to: Self.file, options: .atomic)
  }
}
