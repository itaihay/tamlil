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
    let allowingCellular: Bool
  }

  private struct State {
    var files: [String: Data]
    var requests: [Request] = []

    /// The file at which the connection is lost, once, and after how many bytes of it.
    var losing: (file: String, after: Int)?

    /// How many bytes to give of the next file before nothing more comes.
    var stallingAfter: Int?
  }

  private let state: OSAllocatedUnfairLock<State>
  private let changes = AsyncStream.makeStream(of: Connection.self)

  init(_ files: [String: Data]) {
    state = OSAllocatedUnfairLock(initialState: State(files: files))
  }

  var requests: [Request] { state.withLock { $0.requests } }

  func connect(_ connection: Connection) { changes.continuation.yield(connection) }
  func lose(_ file: String = "weights.gguf", after count: Int) {
    state.withLock { $0.losing = (file, count) }
  }
  func stall(after count: Int) { state.withLock { $0.stallingAfter = count } }
  func replace(_ file: String, with data: Data) { state.withLock { $0.files[file] = data } }

  func connections() -> AsyncStream<Connection> { changes.stream }

  func bytes(
    at address: URL, from offset: Int64, allowingCellular: Bool
  ) -> AsyncThrowingStream<Data, any Error> {
    let file = address.lastPathComponent
    let (data, losing, stalling) = state.withLock { state in
      state.requests.append(
        Request(file: file, offset: offset, allowingCellular: allowingCellular))
      let losing = state.losing?.file == file ? state.losing?.after : nil
      if losing != nil { state.losing = nil }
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
    _ model: PinnedModel? = nil, from source: FakeSource? = nil, free: Int64? = nil
  ) throws -> ModelDownload {
    ModelDownload(try model ?? pin(), in: directory, from: source ?? self.source) { free }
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
  }

  /// Guard the first open on Wi-Fi: the model comes without a tap.
  @Test func downloadsByItselfOnWiFi() async throws {
    let download = try download()
    #expect(download.downloaded == nil)
    download.start()
    source.connect(.wiFi)
    try await wait(for: download) { $0 == .done }

    let model = try #require(download.downloaded)
    #expect(model.id == download.model.id)
    for (name, data) in Self.files {
      #expect(try Data(contentsOf: model.directory.appending(path: name)) == data)
    }
    #expect(source.requests.allSatisfy { !$0.allowingCellular })
  }

  /// Guard a later open: the model that is there is used, and nothing is fetched.
  @Test func usesTheModelThatIsThere() async throws {
    let first = try download()
    first.start()
    source.connect(.wiFi)
    try await wait(for: first) { $0 == .done }
    let count = source.requests.count

    let second = try download()
    second.start()
    #expect(second.state == .done)
    #expect(second.downloaded == first.downloaded)
    #expect(source.requests.count == count)
  }

  /// Guard a phone with no connection: it waits, and starts when there is one.
  @Test func waitsForAConnection() async throws {
    let download = try download()
    download.start()
    source.connect(.none)
    try await Task.sleep(for: .milliseconds(30))
    #expect(download.state == .waitingForConnection)
    #expect(!download.asksForCellular)

    source.connect(.wiFi)
    try await wait(for: download) { $0 == .done }
  }

  /// Guard the person's plan: nothing comes over cellular before they agree.
  @Test func asksBeforeItUsesCellular() async throws {
    let download = try download()
    download.start()
    source.connect(.cellular)
    try await wait(for: download) { $0 == .waitingForWiFi }
    #expect(download.asksForCellular)
    try await Task.sleep(for: .milliseconds(30))
    #expect(source.requests.isEmpty)

    download.allowCellular()
    try await wait(for: download) { $0 == .done }
    #expect(!source.requests.contains { !$0.allowingCellular })
  }

  /// Guard the other answer to the question: Wi-Fi is waited for, and that starts it.
  @Test func startsByItselfWhenWiFiArrivesFirst() async throws {
    let download = try download()
    download.start()
    source.connect(.cellular)
    try await wait(for: download) { $0 == .waitingForWiFi }
    download.leaveForWiFi()
    #expect(download.state == .waitingForWiFi)
    #expect(!download.asksForCellular)

    source.connect(.wiFi)
    try await wait(for: download) { $0 == .done }
  }

  /// Guard both answers against closing the app: the person is not asked again.
  @Test func remembersTheAnswerAboutCellular() async throws {
    try download().leaveForWiFi()
    let left = try download()
    left.start()
    source.connect(.cellular)
    try await wait(for: left) { $0 == .waitingForWiFi }
    #expect(!left.asksForCellular)

    left.allowCellular()
    try await wait(for: left) { $0 == .done }
  }

  /// Guard that agreeing for one model is not agreeing for the next, which may be larger.
  @Test func asksAgainForAnotherModel() async throws {
    try download().allowCellular()
    let next = try download(pin(commit: "2"))
    next.start()
    source.connect(.cellular)
    try await wait(for: next) { $0 == .waitingForWiFi }
    #expect(next.asksForCellular)
  }

  /// Guard a phone that leaves Wi-Fi halfway: what is left waits for a yes.
  @Test func stopsWhenThePhoneChangesToCellular() async throws {
    let download = try download()
    source.stall(after: 4)
    download.start()
    source.connect(.wiFi)
    try await wait(for: download) { $0 == .downloading(0.25) }

    source.connect(.cellular)
    try await wait(for: download) { $0 == .waitingForWiFi }
    #expect(source.requests.count == 1)

    source.connect(.wiFi)
    try await wait(for: download) { $0 == .done }
    #expect(source.requests[1].offset == 4)
  }

  /// Guard a damaged or swapped file: it is deleted and never used, and fetched anew.
  @Test(arguments: ["012345678X", "01234567890123"])
  func neverUsesAFileThatIsNotTheOnePinned(_ wrong: String) async throws {
    source.replace("weights.gguf", with: Data(wrong.utf8))
    let download = try download()
    download.start()
    source.connect(.wiFi)
    try await wait(for: download) { $0 == .failed(.damaged) }
    #expect(download.downloaded == nil)

    // Not by itself, since the next is most likely no better.
    source.connect(.wiFi)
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
    download.start()
    source.connect(.wiFi)
    try await wait(for: download) { $0 == .failed(.connectionLost) }

    download.retry()
    try await wait(for: download) { $0 == .done }
    #expect(
      source.requests.map { "\($0.file) \($0.offset)" }
        == ["weights.gguf 0", "weights.gguf 7", "words.txt 0"])
  }

  /// Guard coming back to the app, and to the network, after the connection was lost:
  /// neither needs a tap.
  @Test(arguments: [true, false])
  func resumesByItself(_ onReturning: Bool) async throws {
    let download = try download()
    source.lose(after: 7)
    download.start()
    source.connect(.wiFi)
    try await wait(for: download) { $0 == .failed(.connectionLost) }

    if onReturning { download.returnedToForeground() } else { source.connect(.wiFi) }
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
    closed?.start()
    first.connect(.wiFi)
    try await wait(for: closed!) { $0 == .failed(.connectionLost) }
    closed = nil

    let download = try download()
    download.start()
    source.connect(.wiFi)
    try await wait(for: download) { $0 == .done }
    #expect(source.requests.map { "\($0.file) \($0.offset)" } == rest)
  }

  /// Guard a full phone: it is said before anything is fetched, with what is needed.
  @Test func saysThatThereIsTooLittleSpaceBeforeItStarts() async throws {
    let download = try download(free: 15)
    download.start()
    source.connect(.wiFi)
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
    first.start()
    source.connect(.wiFi)
    try await wait(for: first) { $0 == .failed(.connectionLost) }

    let source = FakeSource(Self.files)
    let second = try download(from: source, free: 9)
    second.start()
    source.connect(.wiFi)
    try await wait(for: second) { $0 == .done }
  }

  /// Guard an update of the app that pins another model: the one on the phone stays in use
  /// until the new one is whole, and is then deleted.
  @Test func keepsTheOldModelUntilTheNewOneIsThere() async throws {
    let old = try download()
    old.start()
    source.connect(.wiFi)
    try await wait(for: old) { $0 == .done }
    let oldModel = try #require(old.downloaded)

    let source = FakeSource(Self.files)
    source.lose(after: 7)
    let new = try download(pin(commit: "2"), from: source)
    #expect(new.downloaded == oldModel)
    new.start()
    source.connect(.wiFi)
    try await wait(for: new) { $0 == .failed(.connectionLost) }
    #expect(new.downloaded == oldModel)
    #expect(FileManager.default.fileExists(atPath: oldModel.directory.path))

    new.retry()
    try await wait(for: new) { $0 == .done }
    #expect(new.downloaded?.id.commit == "2")
    #expect(try names(in: directory).count == 1)
  }

  /// Guard the phone's space: what arrived of a model that is no longer wanted goes.
  @Test func deletesWhatArrivedOfAModelNoLongerWanted() async throws {
    let old = try download()
    source.lose(after: 7)
    old.start()
    source.connect(.wiFi)
    try await wait(for: old) { $0 == .failed(.connectionLost) }

    let source = FakeSource(Self.files)
    let new = try download(pin(commit: "2"), from: source)
    new.start()
    source.connect(.wiFi)
    try await wait(for: new) { $0 == .done }
    #expect(try names(in: directory).count == 1)
  }
}
