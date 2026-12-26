import Foundation
import Observation

/// Say where the download of a model stands.
public enum ModelDownloadState: Equatable, Sendable {
  /// It starts by itself once the phone is connected.
  case waitingForConnection

  /// The phone is on cellular, and the person has not agreed to that. It starts by itself
  /// on Wi-Fi.
  case waitingForWiFi

  /// This much of it is on the phone, from 0 to 1.
  case downloading(Double)

  case failed(ModelDownloadFailure)

  /// The model is on the phone.
  case done
}

/// Why a download stopped, in the words shown for it.
public enum ModelDownloadFailure: Error, Equatable, Sendable {
  case connectionLost

  /// A file did not hold what it should, and was deleted.
  case damaged

  /// There is no room for the `needed` bytes that are still to come.
  case noSpace(needed: Int64, free: Int64)

  /// A file could not be written.
  case notSaved

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .connectionLost: "The download stopped. What has arrived is kept."
    case .damaged: "The download was damaged, and the damaged part was deleted."
    case .noSpace(let needed, let free):
      "There isn't enough free space on this iPhone. The download needs "
        + "\(sizeText(Int(needed))), and \(sizeText(Int(free))) is free."
    case .notSaved: "The download couldn't be saved on this iPhone."
    }
  }
}

/// Bring one model to the phone and keep it there.
///
/// It downloads by itself on Wi-Fi, and on cellular once the person has agreed to that.
/// What has arrived outlasts the app, so that no byte is fetched twice, and nothing is used
/// before the whole model is there and checked. While another version is on its way, the one
/// that is there stays in use.
///
/// It knows nothing about what the model is for.
@MainActor
@Observable
public final class ModelDownload {
  /// The model that is to be on the phone.
  public let model: PinnedModel

  public private(set) var state = ModelDownloadState.waitingForConnection

  /// The model that can be used now, which may be an earlier one than `model`.
  public private(set) var downloaded: DownloadedModel?

  /// Whether the person has said that it should wait for Wi-Fi, so that they need not be
  /// asked again by themselves.
  public private(set) var isLeftForWiFi: Bool

  @ObservationIgnored private let folder: ModelFolder
  @ObservationIgnored private let source: any ModelSource
  @ObservationIgnored private let freeSpace: @Sendable () -> Int64?

  /// How the phone is connected, once that is known.
  @ObservationIgnored private var connection: Connection?

  /// What follows the connection, once `start()` was called.
  @ObservationIgnored private var watch: Task<Void, Never>?

  /// The last attempt to download it, which may be over or cancelled.
  @ObservationIgnored private var attempt: Task<Void, Never>?

  /// Tells the last attempt apart from those before it.
  @ObservationIgnored private var attemptNumber = 0

  /// Bring `model` into a folder of its own in `directory`, which holds nothing else than
  /// what this makes. Nothing is fetched before `start()`.
  ///
  /// `freeSpace` returns how many bytes the phone has room for, or `nil` if it cannot tell.
  public init(
    _ model: PinnedModel, in directory: URL, from source: any ModelSource,
    freeSpace: @escaping @Sendable () -> Int64?
  ) {
    self.model = model
    self.source = source
    self.freeSpace = freeSpace
    folder = ModelFolder(directory: directory, model: model)
    downloaded = folder.downloaded()
    isLeftForWiFi = folder.has(.leftForWiFi)
    if downloaded?.id == model.id {
      folder.deleteOthers()
      state = .done
    }
  }

  /// Whether the person has yet to be asked if it may use cellular.
  public var asksForCellular: Bool { state == .waitingForWiFi && !isLeftForWiFi }

  /// Download the model as soon as the connection allows, unless it is there. Only the first
  /// call does anything.
  public func start() {
    guard watch == nil, state != .done else { return }
    let connections = source.connections()
    watch = Task { [weak self] in
      for await connection in connections { self?.changed(to: connection) }
    }
  }

  /// Download it over cellular too, as the person has agreed to.
  public func allowCellular() {
    folder.add(.cellularAllowed)
    if state == .waitingForWiFi { proceed() }
  }

  /// Leave it until the phone is on Wi-Fi, as the person has asked for.
  public func leaveForWiFi() {
    folder.add(.leftForWiFi)
    isLeftForWiFi = true
  }

  /// Go on after a failure.
  public func retry() {
    if case .failed = state { proceed() }
  }

  /// Go on if the connection was lost, as it is when the app was left for a while.
  ///
  /// Call it whenever the app comes to the foreground.
  public func returnedToForeground() {
    if state == .failed(.connectionLost) { proceed() }
  }

  private func changed(to connection: Connection) {
    self.connection = connection
    switch state {
    case .done: break
    case .downloading:
      if !mayDownload {
        stop()
        proceed()
      }
    // The rest is for the person to do something about first.
    case .waitingForConnection, .waitingForWiFi, .failed(.connectionLost): proceed()
    case .failed: break
    }
  }

  private var mayDownload: Bool {
    switch connection {
    case .wiFi: true
    case .cellular: folder.has(.cellularAllowed)
    case .some(.none), nil: false
    }
  }

  /// Download what is missing, or say what that waits for.
  private func proceed() {
    guard mayDownload else {
      state = connection == .cellular ? .waitingForWiFi : .waitingForConnection
      return
    }
    attemptNumber += 1
    let number = attemptNumber
    let earlier = attempt
    let folder = folder
    let source = source
    let freeSpace = freeSpace
    let allowingCellular = folder.has(.cellularAllowed)
    state = .downloading(folder.fractionArrived)
    attempt = Task { [weak self] in
      // It may still be writing to the same file.
      await earlier?.value
      let (progress, report) = AsyncStream.makeStream(
        of: Double.self, bufferingPolicy: .bufferingNewest(1))
      let work = Task.detached(priority: .utility) {
        defer { report.finish() }
        return try await folder.complete(
          from: source, allowingCellular: allowingCellular, freeSpace: freeSpace
        ) { report.yield($0) }
      }
      await withTaskCancellationHandler {
        for await fraction in progress {
          if let self, self.attemptNumber == number { self.state = .downloading(fraction) }
        }
        let result = await work.result
        guard let self, self.attemptNumber == number else { return }
        self.ended(result)
      } onCancel: {
        work.cancel()
      }
    }
  }

  /// Stop downloading, and have nothing more come of it.
  private func stop() {
    attemptNumber += 1
    attempt?.cancel()
  }

  private func ended(_ result: Result<DownloadedModel, any Error>) {
    switch result {
    case .success(let model):
      downloaded = model
      state = .done
      folder.deleteOthers()
      watch?.cancel()
    case .failure(let error):
      state = .failed(error as? ModelDownloadFailure ?? .connectionLost)
    }
  }
}

/// Keep the files of one model, and what the person has said about its download.
///
/// They arrive in a folder that is renamed once all are there and checked, so a folder by
/// the model's own name holds the whole model.
private struct ModelFolder: Sendable {
  /// Something the person said, kept as an empty file for as long as the model is on its way.
  enum Mark: String {
    case cellularAllowed = "cellular allowed"
    case leftForWiFi = "left for Wi-Fi"
  }

  /// The file that says which model a folder holds.
  private static let label = "Model.json"

  /// What the name of a folder ends with whose model is not all there.
  private static let unfinished = ".download"

  let directory: URL
  let model: PinnedModel

  private var finished: URL { folder(model.folderName) }
  private var arriving: URL { folder(model.folderName + Self.unfinished) }

  // The hint keeps two addresses of one folder equal, whether or not it is there yet.
  private func folder(_ name: String) -> URL {
    directory.appending(path: name, directoryHint: .isDirectory)
  }

  /// Return the model that is there whole, or else another that is.
  func downloaded() -> DownloadedModel? {
    let models = contents().compactMap { folder -> DownloadedModel? in
      guard !folder.lastPathComponent.hasSuffix(Self.unfinished),
        let label = try? Data(contentsOf: folder.appending(path: Self.label)),
        let id = try? JSONDecoder().decode(ModelID.self, from: label)
      else { return nil }
      return DownloadedModel(id: id, directory: folder)
    }
    return models.first { $0.id == model.id } ?? models.first
  }

  /// Delete every other model, also what has arrived of one.
  func deleteOthers() {
    for folder in contents() where folder.lastPathComponent != model.folderName {
      try? FileManager.default.removeItem(at: folder)
    }
  }

  func has(_ mark: Mark) -> Bool { exists(arriving.appending(path: mark.rawValue)) }

  func add(_ mark: Mark) {
    try? FileManager.default.createDirectory(at: arriving, withIntermediateDirectories: true)
    try? Data().write(to: arriving.appending(path: mark.rawValue))
  }

  /// How much of the model has arrived, from 0 to 1.
  var fractionArrived: Double { fraction(bytesArrived) }

  /// Fetch what is missing of the model, and return it once all of it is there and checked.
  ///
  /// `report` is told how much has arrived, from 0 to 1.
  func complete(
    from source: any ModelSource, allowingCellular: Bool, freeSpace: @Sendable () -> Int64?,
    following report: @Sendable (Double) -> Void
  ) async throws -> DownloadedModel {
    let missing = model.size - bytesArrived
    if let free = freeSpace(), free < missing {
      throw ModelDownloadFailure.noSpace(needed: missing, free: free)
    }
    do {
      deleteUnfinishedOthers()
      try FileManager.default.createDirectory(at: arriving, withIntermediateDirectories: true)
      for file in model.files where !exists(checked(file)) {
        try await fetch(file, from: source, allowingCellular: allowingCellular) {
          report(fractionArrived)
        }
      }
      for mark in [Mark.cellularAllowed, .leftForWiFi] where has(mark) {
        try FileManager.default.removeItem(at: arriving.appending(path: mark.rawValue))
      }
      try JSONEncoder().encode(model.id).write(to: arriving.appending(path: Self.label))
      try FileManager.default.moveItem(at: arriving, to: finished)
      return DownloadedModel(id: model.id, directory: finished)
    } catch let failure as ModelDownloadFailure {
      throw failure
    } catch let cancellation as CancellationError {
      throw cancellation
    } catch {
      throw ModelDownloadFailure.notSaved
    }
  }

  /// Fetch what is missing of `file`, and keep it if it holds what it should.
  private func fetch(
    _ file: PinnedModel.File, from source: any ModelSource, allowingCellular: Bool,
    following report: () -> Void
  ) async throws {
    let part = part(of: file)
    if !exists(part) { try Data().write(to: part) }
    var length = size(of: part)
    if length < file.size {
      let handle = try FileHandle(forWritingTo: part)
      defer { try? handle.close() }
      try handle.seekToEnd()
      var bytes = source.bytes(
        at: model.address(of: file), from: length, allowingCellular: allowingCellular
      ).makeAsyncIterator()
      // Once it is too long it is the wrong file, whatever else is still to come.
      while length <= file.size {
        let next: Data?
        do { next = try await bytes.next() } catch { throw ModelDownloadFailure.connectionLost }
        guard let next else { break }
        try handle.write(contentsOf: next)
        length += Int64(next.count)
        report()
      }
      try Task.checkCancellation()
      guard length >= file.size else { throw ModelDownloadFailure.connectionLost }
    }
    guard length == file.size, try sha256(of: part) == file.sha256 else {
      try FileManager.default.removeItem(at: part)
      throw ModelDownloadFailure.damaged
    }
    try FileManager.default.moveItem(at: part, to: checked(file))
  }

  /// Delete what has arrived of any other model, which is no longer wanted.
  private func deleteUnfinishedOthers() {
    for folder in contents()
    where folder.lastPathComponent.hasSuffix(Self.unfinished)
      && folder.lastPathComponent != arriving.lastPathComponent
    {
      try? FileManager.default.removeItem(at: folder)
    }
  }

  private var bytesArrived: Int64 {
    model.files.reduce(0) { total, file in
      total + (exists(checked(file)) ? file.size : min(size(of: part(of: file)), file.size))
    }
  }

  private func fraction(_ bytes: Int64) -> Double {
    model.size > 0 ? Double(bytes) / Double(model.size) : 0
  }

  /// Where `file` is once it is found to hold what it should.
  private func checked(_ file: PinnedModel.File) -> URL { arriving.appending(path: file.name) }

  /// Where `file` is until then.
  private func part(of file: PinnedModel.File) -> URL {
    arriving.appending(path: file.name + ".part")
  }

  private func contents() -> [URL] {
    let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
    return (names ?? []).map(folder)
  }

  private func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

  private func size(of file: URL) -> Int64 {
    let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
    return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
  }
}
