import Foundation
import Testing
import os

@testable import TamlilCore

/// Stand in for the network: hold files by their address, and note what is asked for.
private final class FakeSource: ModelSource, Sendable {
  struct Lost: Error {}

  struct Request: Equatable {
    let file: String
    let offset: Int64
  }

  private struct State {
    var files: [String: Data]
    var requests: [Request] = []

    /// The file at which the connection is lost, and after how many bytes each time.
    var losing: (file: String, after: [Int])?

    /// How many bytes to give of the next file before nothing more comes.
    var stallingAfter: Int?
  }

  private let state: OSAllocatedUnfairLock<State>
  private let changes = AsyncStream.makeStream(of: Bool.self)

  init(_ files: [String: Data]) {
    state = OSAllocatedUnfairLock(initialState: State(files: files))
  }

  var requests: [Request] { state.withLock { $0.requests } }

  func connect(toWiFi isOnWiFi: Bool) { changes.continuation.yield(isOnWiFi) }

  /// Lose the connection after `count` bytes of `file`, and then again before any byte unless
  /// it is lost only `once`.
  func lose(_ file: String = "weights.gguf", after count: Int, once: Bool = false) {
    state.withLock { $0.losing = (file, once ? [count] : [count, 0]) }
  }
  func stall(after count: Int) { state.withLock { $0.stallingAfter = count } }
  func replace(_ file: String, with data: Data) { state.withLock { $0.files[file] = data } }

  func isOnWiFi() -> AsyncStream<Bool> { changes.stream }

  func bytes(at address: URL, from offset: Int64) -> AsyncThrowingStream<Data, any Error> {
    let file = address.lastPathComponent
    let (data, losing, stalling) = state.withLock { state in
      state.requests.append(Request(file: file, offset: offset))
      var losing: Int?
      if state.losing?.file == file, state.losing?.after.isEmpty == false {
        losing = state.losing?.after.removeFirst()
      }
      defer { state.stallingAfter = nil }
      return (state.files[file], losing, state.stallingAfter)
    }
    return AsyncThrowingStream { continuation in
      guard let data else { return continuation.finish(throwing: Lost()) }
      let rest = data.dropFirst(Int(offset)).prefix(losing ?? stalling ?? .max)
      for start in stride(from: rest.startIndex, to: rest.endIndex, by: 4) {
        continuation.yield(Data(rest[start..<min(start + 4, rest.endIndex)]))
      }
      if losing != nil {
        continuation.finish(throwing: Lost())
      } else if stalling == nil {
        continuation.finish()
      }
    }
  }
}

/// Specify how a model comes to the phone, with a scripted network.
@MainActor
@Suite(.serialized) final class ModelDownloadTests {
  private let directory = FileManager.default.temporaryDirectory
    .appending(path: UUID().uuidString)

  // Of ten and six bytes.
  private static let files = [
    "weights.gguf": Data("0123456789".utf8), "words.txt": Data("abcdef".utf8),
  ]

  private let source = FakeSource(files)

  deinit { try? FileManager.default.removeItem(at: directory) }

  private func pin(commit: String = "1", _ files: [String: Data] = files) throws -> PinnedModel {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let scratch = directory.appending(path: "scratch")
    defer { try? FileManager.default.removeItem(at: scratch) }
    return PinnedModel(
      id: ModelID(repository: "owner/model", commit: commit, variant: "q4"),
      files: try files.sorted { $0.key < $1.key }.map { name, data in
        try data.write(to: scratch)
        return PinnedModel.File(
          path: "folder/\(name)", size: Int64(data.count), sha256: try sha256(of: scratch))
      })
  }

  private func download(
    _ model: PinnedModel? = nil, from source: FakeSource? = nil,
    scheduler: FakeScheduler? = nil, free: Int64? = nil
  ) throws -> ModelDownload {
    ModelDownload(
      try model ?? pin(), in: directory, from: source ?? self.source, scheduler: scheduler
    ) { free }
  }

  /// Have the person ask for the download, as the app does.
  private func ask(for download: ModelDownload) {
    download.start()
    download.download()
  }

  /// Wait until `isSo`, or give up.
  private func wait(
    _ what: Comment, _ location: SourceLocation = #_sourceLocation, until isSo: () -> Bool
  ) async throws {
    for _ in 0..<400 {
      if isSo() { return }
      try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record(what, sourceLocation: location)
  }

  /// Wait until the download is where `isThere` says, or give up.
  private func wait(
    for download: ModelDownload, _ location: SourceLocation = #_sourceLocation,
    until isThere: (ModelDownloadState) -> Bool
  ) async throws {
    for _ in 0..<400 {
      if isThere(download.state) { return }
      try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("It got no further than \(download.state).", sourceLocation: location)
  }

  private func names(in folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
  }

  /// Guard where the files come from: the pinned commit and no other.
  @Test func asksForTheFilesOfThePinnedCommit() throws {
    let model = try pin(commit: "abc")

    #expect(
      model.files.map { model.address(of: $0).absoluteString } == [
        "https://huggingface.co/owner/model/resolve/abc/folder/weights.gguf",
        "https://huggingface.co/owner/model/resolve/abc/folder/words.txt",
      ])
    let elsewhere = PinnedModel.File(
      path: "voices.bin", size: 1, sha256: "",
      from: ModelID(repository: "other/model", commit: "def", variant: ""))
    #expect(
      model.address(of: elsewhere).absoluteString
        == "https://huggingface.co/other/model/resolve/def/voices.bin")
  }

  /// Guard the first open: the person is asked, and nothing is fetched before they answer,
  /// on Wi-Fi or not.
  @Test(arguments: [true, false])
  func asksBeforeItDownloads(_ isOnWiFi: Bool) async throws {
    let download = try download()
    #expect(!download.isFirstQuestionDue)
    download.start()
    source.connect(toWiFi: isOnWiFi)
    try await wait("The question never came.") { download.isFirstQuestionDue }

    try await Task.sleep(for: .milliseconds(30))
    #expect(download.state == .missing)
    #expect(source.requests.isEmpty)
  }

  /// Guard a yes: the whole model comes.
  @Test func downloadsOnceThePersonAgrees() async throws {
    let download = try download()
    #expect(download.downloaded == nil)
    download.start()
    source.connect(toWiFi: true)
    try await wait("The question never came.") { download.isFirstQuestionDue }
    download.download()
    #expect(!download.isFirstQuestionDue)
    try await wait(for: download) { $0 == .done }

    let model = try #require(download.downloaded)
    #expect(model.id == download.model.id)
    for (name, data) in Self.files {
      #expect(try Data(contentsOf: model.directory.appending(path: name)) == data)
    }
  }

  /// Guard a no: nothing is fetched, and later opens don't ask again, but the person can
  /// still ask for it.
  @Test func leavesItWhenThePersonRefuses() async throws {
    let refused = try download()
    refused.start()
    source.connect(toWiFi: true)
    try await wait("The question never came.") { refused.isFirstQuestionDue }
    refused.refuse()
    #expect(!refused.isFirstQuestionDue)

    let source = FakeSource(Self.files)
    let later = try download(from: source)
    later.start()
    source.connect(toWiFi: true)
    try await Task.sleep(for: .milliseconds(30))
    #expect(!later.isFirstQuestionDue)
    #expect(later.state == .missing)
    #expect(source.requests.isEmpty)

    later.download()
    try await wait(for: later) { $0 == .done }
  }

  /// Guard closing the app without an answer: the question comes again.
  @Test func asksAgainIfThereWasNoAnswer() async throws {
    let first = try download()
    first.start()
    source.connect(toWiFi: true)
    try await wait("The question never came.") { first.isFirstQuestionDue }

    let source = FakeSource(Self.files)
    let second = try download(from: source)
    second.start()
    source.connect(toWiFi: true)
    try await wait("The question never came again.") { second.isFirstQuestionDue }
  }

  /// Guard a later open: the model that is there is used, and nothing is asked or fetched.
  @Test func usesTheModelThatIsThere() async throws {
    let first = try download()
    ask(for: first)
    source.connect(toWiFi: true)
    try await wait(for: first) { $0 == .done }

    let source = FakeSource(Self.files)
    let second = try download(from: source)
    second.start()
    source.connect(toWiFi: true)
    try await Task.sleep(for: .milliseconds(30))
    #expect(second.state == .done)
    #expect(!second.isFirstQuestionDue)
    #expect(second.downloaded == first.downloaded)
    #expect(source.requests.isEmpty)
  }

  /// Guard the person's cellular plan: without Wi-Fi a yes fetches nothing, and Wi-Fi starts
  /// it without another tap, also after the app was closed.
  @Test(arguments: [true, false])
  func waitsForWiFi(_ closingTheApp: Bool) async throws {
    var download = try download()
    ask(for: download)
    source.connect(toWiFi: false)
    try await Task.sleep(for: .milliseconds(30))
    #expect(download.state == .waitingForWiFi)
    #expect(source.requests.isEmpty)

    var source = source
    if closingTheApp {
      source = FakeSource(Self.files)
      download = try self.download(from: source)
      #expect(download.state == .waitingForWiFi)
      download.start()
    }
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .done }
    #expect(!download.isFirstQuestionDue)
  }

  /// Guard changing one's mind halfway: nothing more comes, what has arrived is deleted, and
  /// the next open does not take it up again.
  @Test func canBeCancelled() async throws {
    let download = try download()
    source.stall(after: 4)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .downloading(0.25) }

    download.delete()
    #expect(download.state == .missing)
    #expect(!download.isFirstQuestionDue)
    try await wait("What had arrived was not deleted.") {
      (try? self.names(in: self.directory)) == ["Answer.json"]
    }
    #expect(try self.download().state == .missing)

    download.download()
    try await wait(for: download) { $0 == .done }
    #expect(source.requests.map(\.offset) == [0, 0, 0])
  }

  /// Guard deleting a model that is there: its space is free again, and it comes back only
  /// when the person asks for it.
  @Test func canBeDeleted() async throws {
    let download = try download()
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .done }
    let count = source.requests.count

    download.delete()
    #expect(download.downloaded == nil)
    #expect(download.state == .missing)
    try await wait("The model was not deleted.") {
      (try? self.names(in: self.directory)) == ["Answer.json"]
    }
    source.connect(toWiFi: false)
    source.connect(toWiFi: true)
    try await Task.sleep(for: .milliseconds(30))
    #expect(source.requests.count == count)
    #expect(!download.isFirstQuestionDue)

    download.download()
    try await wait(for: download) { $0 == .done }
    #expect(download.downloaded != nil)
  }

  /// Guard two models on one phone: neither the download of one nor its deletion touches the
  /// other.
  @Test func leavesAnotherModelAlone() async throws {
    func model(_ name: String, from source: FakeSource) throws -> ModelDownload {
      let model = try pin(commit: name)
      return ModelDownload(model, in: directory.appending(path: name), from: source) { nil }
    }
    let large = try model("large", from: source)
    ask(for: large)
    source.connect(toWiFi: true)
    try await wait(for: large) { $0 == .done }
    let kept = try #require(large.downloaded)

    let source = FakeSource(Self.files)
    let small = try model("small", from: source)
    ask(for: small)
    source.connect(toWiFi: true)
    try await wait(for: small) { $0 == .done }
    #expect(FileManager.default.fileExists(atPath: kept.directory.path))

    small.delete()
    try await wait("The model was not deleted.") {
      (try? self.names(in: self.directory.appending(path: "small"))) == ["Answer.json"]
    }
    #expect(try model("large", from: source).downloaded == kept)
  }

  /// Guard a phone that leaves Wi-Fi halfway: what is left waits for Wi-Fi.
  @Test func stopsWhenThePhoneLeavesWiFi() async throws {
    let download = try download()
    source.stall(after: 4)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .downloading(0.25) }

    source.connect(toWiFi: false)
    try await wait(for: download) { $0 == .waitingForWiFi }
    #expect(source.requests.count == 1)

    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .done }
    #expect(source.requests[1].offset == 4)
  }

  /// Guard a damaged or swapped file: it is deleted and never used, and fetched anew.
  @Test(arguments: ["012345678X", "01234567890123"])
  func neverUsesAFileThatIsNotTheOnePinned(_ wrong: String) async throws {
    source.replace("weights.gguf", with: Data(wrong.utf8))
    let download = try download()
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .failed(.damaged) }
    #expect(download.downloaded == nil)

    // Not by itself, since the next is most likely no better.
    source.connect(toWiFi: true)
    download.returnedToForeground()
    try await Task.sleep(for: .milliseconds(30))
    #expect(download.state == .failed(.damaged))

    source.replace("weights.gguf", with: Self.files["weights.gguf"]!)
    download.retry()
    try await wait(for: download) { $0 == .done }
    #expect(source.requests.map(\.offset) == [0, 0, 0])
  }

  /// Guard a lost connection: what has arrived is not fetched again.
  @Test func resumesAfterTheConnectionWasLost() async throws {
    let download = try download()
    source.lose(after: 7)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .failed(.connectionLost) }

    download.retry()
    try await wait(for: download) { $0 == .done }
    #expect(
      source.requests.map { "\($0.file) \($0.offset)" }
        == ["weights.gguf 0", "weights.gguf 7", "weights.gguf 7", "words.txt 0"])
  }

  /// Guard a connection that is lost for a moment, as when the app was suspended: the rest is
  /// asked for by itself.
  @Test func goesOnByItselfAfterAMoment() async throws {
    let download = try download()
    source.lose(after: 7, once: true)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .done }
    #expect(source.requests.map(\.offset) == [0, 7, 0])
  }

  /// Guard leaving the app: one background task shows how far the download is, and is
  /// completed with it.
  @Test func goesOnInTheBackground() async throws {
    let scheduler = FakeScheduler()
    let download = try download(scheduler: scheduler)
    source.stall(after: 4)
    ask(for: download)
    #expect(scheduler.requests == 0)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .downloading(0.25) }
    #expect(scheduler.requests == 1)
    let task = scheduler.launch()
    #expect(abs(task.progress.fractionCompleted - 0.25) < 0.01)

    // Without Wi-Fi there is nothing to keep going.
    source.connect(toWiFi: false)
    try await wait(for: download) { $0 == .waitingForWiFi }
    #expect(task.completions == [false])

    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .done }
    #expect(scheduler.requests == 2)
    #expect(scheduler.withdrawals == 1)
  }

  /// Guard a background task that is there until the end: the system is told of the success.
  @Test func completesTheBackgroundTaskWithTheDownload() async throws {
    let scheduler = FakeScheduler()
    let download = try download(scheduler: scheduler)
    scheduler.launchesAtOnce = true
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .done }
    #expect(scheduler.launched.map(\.completions) == [[true]])
  }

  /// Guard the end of the background task, by the system or in its interface: the download
  /// stops, and goes on from there when the person comes back.
  @Test func stopsWithTheBackgroundTaskUntilThePersonReturns() async throws {
    let scheduler = FakeScheduler()
    let download = try download(scheduler: scheduler)
    source.stall(after: 4)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .downloading(0.25) }
    let task = scheduler.launch()

    task.onExpiry?()
    #expect(download.state == .failed(.interrupted))
    #expect(task.completions == [false])
    #expect(source.requests.count == 1)

    download.returnedToForeground()
    try await wait(for: download) { $0 == .done }
    #expect(source.requests[1].offset == 4)
  }

  /// Guard a refusal of the background task: the download is not disturbed, and coming back
  /// asks again.
  @Test func downloadsWithoutABackgroundTask() async throws {
    let scheduler = FakeScheduler()
    scheduler.refuses = true
    let download = try download(scheduler: scheduler)
    source.stall(after: 4)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .downloading(0.25) }

    scheduler.refuses = false
    download.returnedToForeground()
    #expect(download.state == .downloading(0.25))
    #expect(scheduler.requests == 2)
  }

  /// Guard coming back to the app, and to the network, after the connection was lost:
  /// neither needs a tap.
  @Test(arguments: [true, false])
  func resumesByItself(_ onReturning: Bool) async throws {
    let download = try download()
    source.lose(after: 7)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .failed(.connectionLost) }

    if onReturning { download.returnedToForeground() } else { source.connect(toWiFi: true) }
    try await wait(for: download) { $0 == .done }
  }

  /// Guard closing the app halfway: the next one takes up both the part of a file and the
  /// file that was there already.
  @Test(arguments: [
    ("weights.gguf", 7, ["weights.gguf 7", "words.txt 0"]), ("words.txt", 2, ["words.txt 2"]),
  ])
  func resumesAfterTheAppWasClosed(
    _ cut: String, _ count: Int, _ rest: [String]
  ) async throws {
    let first = FakeSource(Self.files)
    first.lose(cut, after: count)
    var closed: ModelDownload? = try download(from: first)
    ask(for: closed!)
    first.connect(toWiFi: true)
    try await wait(for: closed!) { $0 == .failed(.connectionLost) }
    closed = nil

    let download = try download()
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .done }
    #expect(source.requests.map { "\($0.file) \($0.offset)" } == rest)
  }

  /// Guard a full phone: it is said before anything is fetched, with what is needed.
  @Test func saysThatThereIsTooLittleSpaceBeforeItStarts() async throws {
    let download = try download(free: 15)
    ask(for: download)
    source.connect(toWiFi: true)
    try await wait(for: download) { $0 == .failed(.noSpace(needed: 16, free: 15)) }
    #expect(source.requests.isEmpty)
    #expect(
      ModelDownloadFailure.noSpace(needed: 3_110_000_000, free: 1_200_000_000).message
        == "There isn't enough free space on this iPhone. The download needs 3.1\u{A0}GB, and "
        + "1.2\u{A0}GB is free.")
  }

  /// Guard that only what is still to come needs room.
  @Test func needsRoomOnlyForWhatIsMissing() async throws {
    let first = try download()
    source.lose(after: 7)
    ask(for: first)
    source.connect(toWiFi: true)
    try await wait(for: first) { $0 == .failed(.connectionLost) }

    let source = FakeSource(Self.files)
    let second = try download(from: source, free: 9)
    ask(for: second)
    source.connect(toWiFi: true)
    try await wait(for: second) { $0 == .done }
  }

  /// Guard an update of the app that pins another model: the one on the phone stays in use
  /// until the new one is whole, and is then deleted.
  @Test func keepsTheOldModelUntilTheNewOneIsThere() async throws {
    let old = try download()
    ask(for: old)
    source.connect(toWiFi: true)
    try await wait(for: old) { $0 == .done }
    let oldModel = try #require(old.downloaded)

    let source = FakeSource(Self.files)
    source.lose(after: 7)
    let new = try download(pin(commit: "2"), from: source)
    #expect(new.downloaded == oldModel)
    // Without asking, since the person has agreed to have it.
    new.start()
    source.connect(toWiFi: true)
    try await wait(for: new) { $0 == .failed(.connectionLost) }
    #expect(!new.isFirstQuestionDue)
    #expect(new.downloaded == oldModel)
    #expect(FileManager.default.fileExists(atPath: oldModel.directory.path))

    new.retry()
    try await wait(for: new) { $0 == .done }
    #expect(new.downloaded?.id.commit == "2")
    #expect(try names(in: directory).count { $0 != "Answer.json" } == 1)
  }

  /// Guard the phone's space: what arrived of a model that is no longer wanted goes.
  @Test func deletesWhatArrivedOfAModelNoLongerWanted() async throws {
    let old = try download()
    source.lose(after: 7)
    ask(for: old)
    source.connect(toWiFi: true)
    try await wait(for: old) { $0 == .failed(.connectionLost) }

    let source = FakeSource(Self.files)
    let new = try download(pin(commit: "2"), from: source)
    ask(for: new)
    source.connect(toWiFi: true)
    try await wait(for: new) { $0 == .done }
    #expect(try names(in: directory).count { $0 != "Answer.json" } == 1)
  }
}
