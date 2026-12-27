import Foundation
import Observation

/// Say where the download of a model stands.
public enum ModelDownloadState: Equatable, Sendable {
  /// The model is not on the phone, and nothing brings it there before the person asks for
  /// that.
  case missing

  /// It was asked for, and starts by itself once the phone is on Wi-Fi.
  case waitingForWiFi

  /// This much of it is on the phone, from 0 to 1.
  case downloading(Double)

  case failed(ModelDownloadFailure)

  /// The model is on the phone.
  case done

  public var isDownloading: Bool { if case .downloading = self { true } else { false } }
}

/// Why a download stopped, in the words shown for it.
public enum ModelDownloadFailure: Error, Equatable, Sendable {
  case connectionLost

  /// The system ended it in the background, or the person did in the system's interface.
  case interrupted

  /// A file did not hold what it should, and was deleted.
  case damaged

  /// There is no room for the `needed` bytes that are still to come.
  case noSpace(needed: Int64, free: Int64)

  /// A file could not be written.
  case notSaved

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .connectionLost: "The connection was lost. What has arrived is kept."
    case .interrupted: "The download was interrupted. What has arrived is kept."
    case .damaged: "The download was damaged, and the damaged part was deleted."
    case .noSpace(let needed, let free):
      "There isn't enough free space on this iPhone. The download needs "
        + "\(sizeText(Int(needed))), and \(sizeText(Int(free))) is free."
    case .notSaved: "The download couldn't be saved on this iPhone."
    }
  }
}

/// Bring one model to the phone once the person asks for it, and keep it there.
///
/// Nothing is fetched before that, and nothing over cellular ever.
/// What has arrived outlasts the app, so that no byte is fetched twice, and nothing is used
/// before the whole model is there and checked. While another version is on its way, the one
/// that is there stays in use.
///
/// It goes on when the person leaves the app, for as long as the system allows, and takes up
/// what is left when they come back.
///
/// It knows nothing about what the model is for.
@MainActor
@Observable
public final class ModelDownload {
  /// The model that is to be on the phone.
  public let model: PinnedModel

  public private(set) var state: ModelDownloadState

  /// The model that can be used now, which may be an earlier version than `model`.
  public private(set) var downloaded: DownloadedModel?

  /// Whether the phone is on Wi-Fi, once that is known.
  private var isOnWiFi: Bool?

  /// Whether the person wants the model, if they were ever asked.
  private var isWanted: Bool?

  @ObservationIgnored private let folder: ModelFolder
  @ObservationIgnored private let source: any ModelSource
  @ObservationIgnored private let freeSpace: @Sendable () -> Int64?

  /// What keeps it going once the app is left, or `nil` if nothing does.
  @ObservationIgnored private let continued: ContinuedWork?

  /// Whether something still needs the files of a model that is on the phone.
  @ObservationIgnored private let isAtWork: @MainActor (ModelID) -> Bool

  /// Its part in that, for as long as it is downloading.
  @ObservationIgnored private var member: ContinuedWork.Member?

  /// What follows whether there is Wi-Fi, once `start()` was called.
  @ObservationIgnored private var watch: Task<Void, Never>?

  /// The last attempt to download the model, or to delete it, which may be over or cancelled.
  @ObservationIgnored private var attempt: Task<Void, Never>?

  /// The version that `downloaded` replaced, until its files are deleted.
  @ObservationIgnored private var earlier: ModelID?

  /// Tells the last attempt apart from those before it.
  @ObservationIgnored private var attemptNumber = 0

  /// Bring `model` into `directory`, which holds nothing else than what this makes: another
  /// version of the model that is there is replaced, and a different model needs a directory of
  /// its own. Nothing is fetched before `start()`.
  ///
  /// `freeSpace` returns how many bytes the phone has room for, or `nil` if it cannot tell.
  /// `scheduler` gives leave to go on in the background, for this download alone.
  public convenience init(
    _ model: PinnedModel, in directory: URL, from source: any ModelSource,
    scheduler: (any BackgroundTaskScheduler)? = nil,
    freeSpace: @escaping @Sendable () -> Int64?
  ) {
    self.init(
      model, in: directory, from: source,
      continued: scheduler.map { ContinuedWork(scheduler: $0) }, freeSpace: freeSpace)
  }

  /// Do the same with a background task that is shared with other downloads, for the system
  /// to be asked for one at a time. An earlier version that `isAtWork` is kept beside the new
  /// one until it no longer is.
  init(
    _ model: PinnedModel, in directory: URL, from source: any ModelSource,
    continued: ContinuedWork?, freeSpace: @escaping @Sendable () -> Int64?,
    isAtWork: @escaping @MainActor (ModelID) -> Bool = { _ in false }
  ) {
    self.model = model
    self.source = source
    self.freeSpace = freeSpace
    self.continued = continued
    self.isAtWork = isAtWork
    let folder = ModelFolder(directory: directory, model: model)
    let downloaded = folder.downloaded()
    let isWanted = folder.isWanted()
    self.folder = folder
    self.downloaded = downloaded
    self.isWanted = isWanted
    if downloaded?.id == model.id {
      folder.deleteOthers()
      state = .done
    } else {
      state = isWanted == true ? .waitingForWiFi : .missing
    }
  }

  /// Whether something needs the files that are on the phone.
  var isInUse: Bool { [downloaded?.id, earlier].contains { $0.map(isAtWork) == true } }

  /// Whether to ask the person about the download without waiting for them to need it: they
  /// never were asked, and `start()` was called.
  public var isFirstQuestionDue: Bool {
    state == .missing && isWanted == nil && isOnWiFi != nil
  }

  /// Follow whether the phone is on Wi-Fi, and go on with a download that was asked for before
  /// the app was closed. Only the first call does anything.
  public func start() {
    guard watch == nil else { return }
    let changes = source.isOnWiFi()
    watch = Task { [weak self] in
      for await isOnWiFi in changes { self?.changed(isOnWiFi: isOnWiFi) }
    }
  }

  /// Download the model, as the person has asked for, as soon as the phone is on Wi-Fi.
  public func download() {
    guard state == .missing else { return }
    keep(isWanted: true)
    proceed()
  }

  /// Leave the model where it is, and don't ask by itself again.
  public func refuse() {
    if state == .missing { keep(isWanted: false) }
  }

  /// Delete the model, or what has arrived of it, and bring it back only when the person asks
  /// for it again.
  public func delete() {
    stop()
    keep(isWanted: false)
    downloaded = nil
    earlier = nil
    state = .missing
    let before = attempt
    let folder = folder
    attempt = Task.detached(priority: .utility) {
      // It may still be writing.
      await before?.value
      folder.deleteAll()
    }
  }

  /// Go on after a failure.
  public func retry() {
    if case .failed = state { proceed() }
  }

  /// Go on if it was cut off, as it may be when the app was left for a while.
  ///
  /// Call it whenever the app comes to the foreground.
  public func returnedToForeground() {
    deleteEarlier()
    switch state {
    case .failed(.connectionLost), .failed(.interrupted): proceed()
    default: continued?.returnedToForeground()
    }
  }

  private func keep(isWanted: Bool) {
    self.isWanted = isWanted
    folder.keep(isWanted: isWanted)
  }

  private func changed(isOnWiFi: Bool) {
    self.isOnWiFi = isOnWiFi
    switch state {
    case .missing, .done: break
    case .downloading:
      if !isOnWiFi {
        stop()
        state = .waitingForWiFi
      }
    // The rest is for the person to do something about first, or to come back for.
    case .waitingForWiFi, .failed(.connectionLost): proceed()
    case .failed: break
    }
  }

  /// Download what is missing, or wait for Wi-Fi.
  private func proceed() {
    guard isOnWiFi == true else {
      state = .waitingForWiFi
      return
    }
    attemptNumber += 1
    let number = attemptNumber
    let earlier = attempt
    let folder = folder
    let source = source
    let freeSpace = freeSpace
    let fractionBefore = folder.fractionArrived
    if member == nil { member = continued?.add { [weak self] _ in self?.interrupt() } }
    show(fractionBefore)
    attempt = Task { [weak self] in
      // It may still be writing to the same file.
      await earlier?.value
      let (progress, report) = AsyncStream.makeStream(
        of: Double.self, bufferingPolicy: .bufferingNewest(1))
      let work = Task.detached(priority: .utility) {
        defer { report.finish() }
        return try await folder.complete(
          from: source, freeSpace: freeSpace
        ) { report.yield($0) }
      }
      await withTaskCancellationHandler {
        for await fraction in progress {
          if let self, self.attemptNumber == number { self.show(fraction) }
        }
        let result = await work.result
        guard let self, self.attemptNumber == number else { return }
        // Lost, but not at once, so it is worth asking for the rest.
        if case .failure(ModelDownloadFailure.connectionLost) = result,
          folder.fractionArrived > fractionBefore
        {
          self.proceed()
        } else {
          self.ended(result)
        }
      } onCancel: {
        work.cancel()
      }
    }
  }

  private func show(_ fraction: Double) {
    state = .downloading(fraction)
    member?.report(fraction)
  }

  /// Stop because the leave to work in the background is over, though the app may be open.
  private func interrupt() {
    stop()
    state = .failed(.interrupted)
  }

  /// Stop downloading, and have nothing more come of it.
  private func stop() {
    attemptNumber += 1
    attempt?.cancel()
    endMember(finished: false)
  }

  private func endMember(finished: Bool) {
    let member = member
    self.member = nil
    member?.end(finished: finished)
  }

  /// Delete the version that was there before, unless something still needs it. Then it goes
  /// when the person comes back to the app, or when that is next opened.
  private func deleteEarlier() {
    guard let earlier, !isAtWork(earlier) else { return }
    self.earlier = nil
    folder.deleteOthers()
  }

  private func ended(_ result: Result<DownloadedModel, any Error>) {
    switch result {
    case .success(let model):
      endMember(finished: true)
      earlier = downloaded?.id
      downloaded = model
      state = .done
      if earlier == nil { folder.deleteOthers() } else { deleteEarlier() }
    case .failure(let error):
      endMember(finished: false)
      state = .failed(error as? ModelDownloadFailure ?? .connectionLost)
    }
  }
}

/// Keep the files of one model, and what the person has said about its download.
///
/// They arrive in a folder that is renamed once all are there and checked, so a folder by
/// the model's own name holds the whole model.
private struct ModelFolder: Sendable {
  private struct Answer: Codable {
    let isWanted: Bool
  }

  /// The file that holds the person's answer, beside the folders of the models.
  private static let answerName = "Answer.json"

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

  /// Delete the models that are there, also what has arrived of one.
  func deleteAll() {
    for folder in contents() { try? FileManager.default.removeItem(at: folder) }
  }

  /// Return whether the person wants the model, or `nil` if they never said.
  func isWanted() -> Bool? {
    guard let data = try? Data(contentsOf: answerFile) else { return nil }
    return try? JSONDecoder().decode(Answer.self, from: data).isWanted
  }

  func keep(isWanted: Bool) {
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try? JSONEncoder().encode(Answer(isWanted: isWanted)).write(to: answerFile, options: .atomic)
  }

  private var answerFile: URL { directory.appending(path: Self.answerName) }

  /// How much of the model has arrived, from 0 to 1.
  var fractionArrived: Double { fraction(bytesArrived) }

  /// Fetch what is missing of the model, and return it once all of it is there and checked.
  ///
  /// `report` is told how much has arrived, from 0 to 1, up to a thousand times.
  func complete(
    from source: any ModelSource, freeSpace: @Sendable () -> Int64?,
    following report: @Sendable (Double) -> Void
  ) async throws -> DownloadedModel {
    let missing = model.size - bytesArrived
    if let free = freeSpace(), free < missing {
      throw ModelDownloadFailure.noSpace(needed: missing, free: free)
    }
    do {
      deleteUnfinishedOthers()
      try FileManager.default.createDirectory(at: arriving, withIntermediateDirectories: true)
      var arrived = bytesArrived
      var reported = arrived
      for file in model.files where !exists(checked(file)) {
        try await fetch(file, from: source) { count in
          arrived += count
          guard arrived - reported >= model.size / 1_000 else { return }
          reported = arrived
          report(min(fraction(arrived), 1))
        }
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

  /// Fetch what is missing of `file`, and keep it if it holds what it should. `report` is
  /// told of each number of bytes that arrive.
  private func fetch(
    _ file: PinnedModel.File, from source: any ModelSource,
    following report: (Int64) -> Void
  ) async throws {
    let part = part(of: file)
    if !exists(part) { try Data().write(to: part) }
    var length = size(of: part)
    if length < file.size {
      let handle = try FileHandle(forWritingTo: part)
      defer { try? handle.close() }
      try handle.seekToEnd()
      var bytes = source.bytes(at: model.address(of: file), from: length)
        .makeAsyncIterator()
      // Once it is too long it is the wrong file, whatever else is still to come.
      while length <= file.size {
        let next: Data?
        do { next = try await bytes.next() } catch { throw ModelDownloadFailure.connectionLost }
        guard let next else { break }
        try handle.write(contentsOf: next)
        length += Int64(next.count)
        report(Int64(next.count))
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
    return (names ?? []).filter { $0 != Self.answerName }.map(folder)
  }

  private func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

  private func size(of file: URL) -> Int64 {
    let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
    return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
  }
}
