import Foundation
import Testing

@testable import TamlilCore

/// Specify the choice between the speech model that is part of the app and a larger one, with
/// a scripted network.
@MainActor
@Suite(.serialized) final class SpeechModelsTests {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private let settings = freshSettings()
  private let source = HoldingSource()
  private let builtIn = ModelID(repository: "owner/builtin", commit: "1", variant: "int8")

  /// The models that a Recording is being transcribed with or waits for.
  private var atWork: Set<ModelID> = []

  deinit { try? FileManager.default.removeItem(at: root) }

  /// Open the choice as the app does each time it is opened.
  private func open() throws -> SpeechModels {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let scratch = root.appending(path: "scratch")
    try Data("large".utf8).write(to: scratch)
    let larger = PinnedModel(
      id: ModelID(repository: "owner/large", commit: "1", variant: "f16"),
      files: [PinnedModel.File(path: "large", size: 5, sha256: try sha256(of: scratch))])
    let models = SpeechModels(
      builtIn: builtIn, larger: larger, in: root.appending(path: "large"), from: source,
      settings: settings, freeSpace: { nil },
      isAtWork: { [unowned self] in atWork.contains($0) })
    models.start()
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

  /// Guard a person who never opens Settings: nothing is fetched.
  @Test func startsWithTheModelThatIsPartOfTheApp() async throws {
    let models = try open()
    try await Task.sleep(for: .milliseconds(50))
    #expect(models.current == builtIn)
    #expect(models.available == [builtIn])
    #expect(!models.isLargerChosen)
    #expect(source.requests.isEmpty)
  }

  /// Guard the switch: Recordings are transcribed with the model before until the larger one
  /// is there, also after a restart.
  @Test func usesTheLargerModelOnceItIsThere() async throws {
    source.hold("large")
    let models = try open()
    models.chooseLarger()
    try await wait { models.isDownloading }
    #expect(models.isLargerChosen)
    #expect(models.current == builtIn)

    source.hold("large", false)
    let reopened = try open()
    #expect(reopened.isLargerChosen)
    try await wait { reopened.download.state == .done }
    #expect(reopened.current == reopened.download.model.id)
    #expect(reopened.available == [builtIn, reopened.download.model.id])

    reopened.chooseBuiltIn()
    #expect(reopened.current == builtIn)
    #expect(reopened.available.count == 2)
    #expect(try !open().isLargerChosen)
  }

  /// Guard cancelling: what has arrived goes, and the other is the chosen one again.
  @Test func dropsAnUnfinishedDownloadThatIsNoLongerWanted() async throws {
    source.hold("large")
    let models = try open()
    models.chooseLarger()
    try await wait { models.isDownloading }

    models.chooseBuiltIn()
    try await wait { models.download.state == .missing }
    #expect(!models.isLargerChosen)
    #expect(models.current == builtIn)
  }

  /// Guard a model that is in use or chosen, which must not go away.
  @Test func deletesTheLargerModelOnlyWhenNothingNeedsIt() async throws {
    let models = try open()
    models.chooseLarger()
    try await wait { models.download.state == .done }
    #expect(!models.canDelete)

    models.chooseBuiltIn()
    atWork = [models.download.model.id]
    #expect(!models.canDelete)
    models.delete()
    #expect(models.download.downloaded != nil)

    atWork = []
    #expect(models.canDelete)
    models.delete()
    try await wait { models.download.downloaded == nil }
    #expect(models.available == [builtIn])
  }
}
