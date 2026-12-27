import Foundation
import Observation

/// Hold the models that Summaries can be written with, and which of them the person chose.
///
/// The one that was chosen is brought to the phone. Until it is there, Summaries are written
/// with another that is. A model stays on the phone until the person deletes it, which they
/// can do only while nothing needs it.
@MainActor
@Observable
public final class SummaryModels {
  private static let key = "summaryModel"

  /// The download of each model there is to choose, the default first.
  public let downloads: [ModelDownload]

  /// The one the person chose, or the default.
  public private(set) var chosen: ModelDownload

  @ObservationIgnored private let settings: UserDefaults
  @ObservationIgnored private let isAtWork: @MainActor (ModelID) -> Bool
  @ObservationIgnored private let makeWriter: @MainActor (DownloadedModel) -> any SummaryWriter

  /// What writes with each model that was used so far, for a model to be in memory only once.
  @ObservationIgnored private var writers: [ModelID: any SummaryWriter] = [:]

  /// Offer `models`, of which the first is the default, each kept in the `directory` of its
  /// own. Nothing is fetched before `start()`.
  ///
  /// The choice is saved in `settings`. `source`, `scheduler` and `freeSpace` are as for a
  /// `ModelDownload`. `isAtWork` tells whether a Summary is being made with a model, or is
  /// waiting for it, and `writer` returns what writes with one that is on the phone.
  public init(
    _ models: [PinnedModel], in directory: (PinnedModel) -> URL, from source: any ModelSource,
    scheduler: (any BackgroundTaskScheduler)? = nil, settings: UserDefaults = .standard,
    freeSpace: @escaping @Sendable () -> Int64?,
    isAtWork: @escaping @MainActor (ModelID) -> Bool,
    writer: @escaping @MainActor (DownloadedModel) -> any SummaryWriter
  ) {
    precondition(!models.isEmpty, "There has to be a model to choose.")
    // One for all, since an update of the app may bring a new version of several at once.
    let continued = scheduler.map { ContinuedWork(scheduler: $0) }
    let downloads = models.map {
      ModelDownload(
        $0, in: directory($0), from: source, continued: continued, freeSpace: freeSpace)
    }
    let saved = settings.string(forKey: Self.key)
    self.downloads = downloads
    chosen = downloads.first { $0.model.id.repository == saved } ?? downloads[0]
    self.settings = settings
    self.isAtWork = isAtWork
    makeWriter = writer
  }

  /// The one that a Summary asked for now is written with, or `nil` while none is on the
  /// phone: the one that was chosen, or until that is there another that is.
  public var current: ModelDownload? {
    chosen.downloaded != nil ? chosen : downloads.first { $0.downloaded != nil }
  }

  /// What writes a Summary that is asked for now, or `nil` while no model is on the phone.
  public var writer: (any SummaryWriter)? {
    guard let model = current?.downloaded else { return nil }
    if let writer = writers[model.id] { return writer }
    let writer = makeWriter(model)
    writers[model.id] = writer
    return writer
  }

  /// Whether any model is on its way.
  public var isDownloading: Bool { downloads.contains { $0.state.isDownloading } }

  /// Write with the model of `download` from now on, and bring it to the phone if it is not
  /// there.
  ///
  /// What has arrived of the one chosen before is deleted unless all of it is there, since
  /// it is no longer wanted.
  public func choose(_ download: ModelDownload) {
    if download !== chosen {
      if chosen.downloaded == nil, chosen.state != .missing { chosen.delete() }
      chosen = download
      settings.set(download.model.id.repository, forKey: Self.key)
    }
    download.download()
  }

  /// Stop bringing the chosen model to the phone, and delete what has arrived of it. If
  /// Summaries are written with another meanwhile, that is the chosen one again.
  public func cancelDownload() {
    guard chosen.downloaded == nil else { return }
    chosen.delete()
    if let current { choose(current) }
  }

  /// Whether the model of `download` is on the phone and nothing needs it: Summaries are
  /// written with another, also those that were asked for before.
  public func canDelete(_ download: ModelDownload) -> Bool {
    guard let model = download.downloaded else { return false }
    return download !== current && !isAtWork(model.id)
  }

  /// Delete the model of `download` from the phone, unless it is needed.
  public func delete(_ download: ModelDownload) {
    if canDelete(download) { download.delete() }
  }

  /// Follow whether the phone is on Wi-Fi, and go on with a download that was asked for
  /// before the app was closed.
  public func start() { for download in downloads { download.start() } }

  /// Go on with a download that was cut off. Call it whenever the app comes to the
  /// foreground.
  public func returnedToForeground() {
    for download in downloads { download.returnedToForeground() }
  }
}
