import Foundation
import Testing
import os

@testable import TamlilCore

/// Stand in for a network that has Wi-Fi, and hold back the files it is told to.
private final class HoldingSource: ModelSource, Sendable {
  private struct State {
    var held: Set<String> = []
    var requests: [String] = []
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  /// The files that were asked for, in order.
  var requests: [String] { state.withLock { $0.requests } }

  /// Give only a part of `file` from now on, or all of it again.
  func hold(_ file: String, _ isHeld: Bool = true) {
    state.withLock { state in
      if isHeld { state.held.insert(file) } else { state.held.remove(file) }
    }
  }

  func isOnWiFi() -> AsyncStream<Bool> { AsyncStream { $0.yield(true) } }

  func bytes(at address: URL, from offset: Int64) -> AsyncThrowingStream<Data, any Error> {
    let file = address.lastPathComponent
    let isHeld = state.withLock { state in
      state.requests.append(file)
      return state.held.contains(file)
    }
    return AsyncThrowingStream { continuation in
      let rest = Data(file.utf8).dropFirst(Int(offset))
      continuation.yield(Data(isHeld ? rest.prefix(1) : rest))
      if !isHeld { continuation.finish() }
    }
  }
}

/// Specify the choice between the models that write Summaries, with a scripted network.
@MainActor
@Suite(.serialized) final class SummaryModelsTests {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private let settings = freshSettings()
  private let source = HoldingSource()

  /// The models that a Summary is being made with or waits for.
  private var atWork: Set<ModelID> = []

  deinit { try? FileManager.default.removeItem(at: root) }

  /// Pin a model whose one file holds its own name.
  private func pin(_ name: String, commit: String = "1") throws -> PinnedModel {
    let scratch = root.appending(path: "scratch")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    try Data(name.utf8).write(to: scratch)
    return PinnedModel(
      id: ModelID(repository: "owner/\(name)", commit: commit, variant: "q4"),
      files: [
        PinnedModel.File(
          path: name, size: Int64(name.utf8.count), sha256: try sha256(of: scratch))
      ])
  }

  /// Open the choice between a large model, the default, and a small one, as the app does
  /// each time it is opened.
  private func open(
    commit: String = "1", scheduler: FakeScheduler? = nil
  ) throws -> SummaryModels {
    let root = root
    let models = SummaryModels(
      [try pin("large", commit: commit), try pin("small", commit: commit)],
      in: { root.appending(path: $0.id.repository.split(separator: "/")[1]) }, from: source,
      scheduler: scheduler, settings: settings, freeSpace: { nil },
      isAtWork: { [unowned self] in atWork.contains($0) },
      writer: { FakeWriter(writing: "", model: "\($0.id.repository) \($0.id.commit)") })
    models.start()
    return models
  }

  /// Open it with the large model on the phone, and with the small one too if `both`.
  private func openWithModels(both: Bool = false) async throws -> SummaryModels {
    let models = try open()
    let (large, small) = (models.downloads[0], models.downloads[1])
    models.choose(large)
    try await wait { large.state == .done }
    if both {
      models.choose(small)
      try await wait { small.state == .done }
      models.choose(large)
    }
    return models
  }

  private func wait(
    _ location: SourceLocation = #_sourceLocation, until isSo: () -> Bool
  ) async throws {
    for _ in 0..<400 {
      if isSo() { return }
      try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("It never came about.", sourceLocation: location)
  }

  /// Whether what is held back of a model has arrived up to there, so that nothing is being
  /// written any more.
  private func isPartlyThere(_ download: ModelDownload) -> Bool {
    if case .downloading(let fraction) = download.state { fraction > 0 } else { false }
  }

  /// The name of the model that a Summary asked for now is written with.
  private func used(_ models: SummaryModels) -> String? {
    models.writer.map { $0.model.commit.replacing("owner/", with: "") }
  }

  // MARK: Choosing

  /// Guard a person who never opens Settings: the default is chosen, asked about, and the
  /// other never fetched.
  @Test func startsWithTheDefault() async throws {
    let models = try open()
    #expect(models.chosen === models.downloads[0])
    #expect(models.current == nil)
    #expect(models.writer == nil)
    try await wait { models.chosen.isFirstQuestionDue }

    models.chosen.download()
    try await wait { models.chosen.state == .done }
    #expect(used(models) == "large 1")
    #expect(models.downloads[1].state == .missing)
    #expect(source.requests == ["large"])
  }

  /// Guard the switch: Summaries go on with the model before until the new one is there, and
  /// from then on with that one.
  @Test func usesTheModelBeforeUntilTheChosenOneIsThere() async throws {
    let models = try await openWithModels()
    let small = models.downloads[1]
    source.hold("small")

    models.choose(small)
    try await wait { isPartlyThere(small) }
    #expect(models.chosen === small)
    #expect(models.current === models.downloads[0])
    #expect(used(models) == "large 1")

    // As if the app had been closed and opened again.
    source.hold("small", false)
    let reopened = try open()
    #expect(reopened.chosen === reopened.downloads[1])
    #expect(used(reopened) == "large 1")
    try await wait { reopened.chosen.state == .done }
    #expect(used(reopened) == "small 1")
    #expect(reopened.downloads[0].state == .done)
  }

  /// Guard switching back and forth once both are there: nothing is fetched again, and each
  /// model has one writer, so that it is in memory once.
  @Test func switchesBetweenModelsOnThePhone() async throws {
    let models = try await openWithModels(both: true)
    let count = source.requests.count
    let writer = models.writer as? FakeWriter

    models.choose(models.downloads[1])
    #expect(used(models) == "small 1")
    models.choose(models.downloads[0])
    #expect(models.writer as? FakeWriter === writer)
    #expect(source.requests.count == count)
    #expect(try open().chosen.model.id.repository == "owner/large")
  }

  /// Guard changing one's mind halfway: what has arrived of the model no longer wanted goes,
  /// and it is not taken up again.
  @Test func dropsAnUnfinishedModelThatIsNoLongerChosen() async throws {
    let models = try await openWithModels()
    let small = models.downloads[1]
    source.hold("small")
    models.choose(small)
    try await wait { isPartlyThere(small) }

    models.choose(models.downloads[0])
    #expect(small.state == .missing)
    #expect(used(models) == "large 1")
    #expect(try open().downloads[1].state == .missing)
  }

  /// Guard cancelling: with another model on the phone that is the chosen one again, and
  /// without one the choice stays, to be downloaded later.
  @Test(arguments: [true, false])
  func cancelsTheDownloadOfTheChosenModel(_ hasAnother: Bool) async throws {
    let models = hasAnother ? try await openWithModels() : try open()
    let small = models.downloads[1]
    source.hold("small")
    models.choose(small)
    try await wait { isPartlyThere(small) }

    models.cancelDownload()
    #expect(small.state == .missing)
    #expect(models.chosen === models.downloads[hasAnother ? 0 : 1])
    #expect(!models.isDownloading)
  }

  // MARK: Deleting

  /// Guard which model can be deleted: the one that is not in use, and never the other.
  @Test func deletesOnlyTheModelThatIsNotInUse() async throws {
    let models = try await openWithModels(both: true)
    let (large, small) = (models.downloads[0], models.downloads[1])
    #expect(!models.canDelete(large))
    #expect(models.canDelete(small))

    models.delete(large)
    #expect(large.state == .done)
    models.delete(small)
    #expect(small.state == .missing)
    #expect(!models.canDelete(small))
    #expect(used(models) == "large 1")
    #expect(try open().downloads[1].downloaded == nil)
  }

  /// Guard a model that Summaries are still written with, though another is chosen and yet to
  /// arrive.
  @Test func keepsTheModelThatStandsInForTheChosenOne() async throws {
    let models = try await openWithModels()
    source.hold("small")
    models.choose(models.downloads[1])
    try await wait { isPartlyThere(models.chosen) }

    #expect(!models.canDelete(models.downloads[0]))
    models.delete(models.downloads[0])
    #expect(used(models) == "large 1")
  }

  /// Guard a Summary that was asked for before the switch: its model stays until it is made.
  @Test func keepsAModelThatASummaryWasAskedForWith() async throws {
    let models = try await openWithModels(both: true)
    let small = models.downloads[1]
    atWork = [small.model.id]
    #expect(!models.canDelete(small))
    models.delete(small)
    #expect(small.state == .done)

    atWork = []
    #expect(models.canDelete(small))
  }

  // MARK: Updates

  /// Guard an update of the app that brings a new version of both: both arrive, under one
  /// background task, and the choice holds.
  @Test func updatesBothModels() async throws {
    let models = try await openWithModels(both: true)
    models.choose(models.downloads[1])
    let scheduler = FakeScheduler()
    source.hold("large")
    source.hold("small")

    let updated = try open(commit: "2", scheduler: scheduler)
    #expect(used(updated) == "small 1")
    try await wait { updated.downloads.allSatisfy(isPartlyThere) }
    #expect(scheduler.requests == 1)

    source.hold("large", false)
    source.hold("small", false)
    let reopened = try open(commit: "2")
    try await wait { reopened.downloads.allSatisfy { $0.state == .done } }
    #expect(used(reopened) == "small 2")
  }

  /// Guard a Summary that was asked for with the version before an update: that one's files
  /// stay beside the new ones until it is made, and are deleted when the person is back.
  @Test func keepsAnEarlierVersionThatASummaryWasAskedForWith() async throws {
    let models = try await openWithModels()
    let earlier = try #require(models.current?.downloaded)
    atWork = [earlier.id]
    let isThere = { FileManager.default.fileExists(atPath: earlier.directory.path) }

    let updated = try open(commit: "2")
    try await wait { updated.chosen.state == .done }
    #expect(used(updated) == "large 2")
    updated.returnedToForeground()
    #expect(isThere())

    atWork = []
    updated.returnedToForeground()
    #expect(!isThere())
    #expect(used(updated) == "large 2")
  }
}
