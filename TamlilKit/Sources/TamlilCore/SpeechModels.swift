import Foundation
import Observation

/// Hold the models that Recordings can be transcribed with, and which of them the person chose:
/// the one that is part of the app, or a larger one that is downloaded.
///
/// Choosing the larger one brings it to the phone. Until it is there, Recordings are
/// transcribed with the other. It stays on the phone until the person deletes it, which they
/// can do only while nothing needs it.
@MainActor
@Observable
public final class SpeechModels {
  private static let key = "speechModel"

  /// The one that is part of the app, which is the default.
  public let builtIn: ModelID

  /// The download of the larger one.
  public let download: ModelDownload

  /// Whether the person chose the larger one.
  public private(set) var isLargerChosen: Bool

  @ObservationIgnored private let settings: UserDefaults

  /// Offer `larger`, which is kept in `directory`, beside the `builtIn` one. Nothing is fetched
  /// before `start()`.
  ///
  /// The choice is saved in `settings`. `source`, `scheduler` and `freeSpace` are as for a
  /// `ModelDownload`. `isAtWork` tells whether a Transcription is running with a model, or
  /// is waiting for it.
  public init(
    builtIn: ModelID, larger: PinnedModel, in directory: URL, from source: any ModelSource,
    scheduler: (any BackgroundTaskScheduler)? = nil, settings: UserDefaults = .standard,
    freeSpace: @escaping @Sendable () -> Int64?,
    isAtWork: @escaping @MainActor (ModelID) -> Bool
  ) {
    self.builtIn = builtIn
    download = ModelDownload(
      larger, in: directory, from: source,
      continued: scheduler.map { ContinuedWork(scheduler: $0) }, freeSpace: freeSpace,
      isAtWork: isAtWork)
    isLargerChosen = settings.string(forKey: Self.key) == larger.id.repository
    self.settings = settings
  }

  /// The one that a Transcription asked for now is made with.
  public var current: ModelID {
    isLargerChosen ? download.downloaded?.id ?? builtIn : builtIn
  }

  /// Every one that is on the phone.
  public var available: [ModelID] { [builtIn] + [download.downloaded?.id].compactMap(\.self) }

  /// Whether the larger one is on its way.
  public var isDownloading: Bool { download.state.isDownloading }

  /// Transcribe with the larger model from now on, and bring it to the phone if it is not
  /// there.
  public func chooseLarger() {
    keep(isLargerChosen: true)
    download.download()
  }

  /// Transcribe with the model that is part of the app from now on. What has arrived of the
  /// larger one is deleted unless all of it is there, since it is no longer wanted.
  public func chooseBuiltIn() {
    keep(isLargerChosen: false)
    if download.downloaded == nil, download.state != .missing { download.delete() }
  }

  /// Whether the larger model is on the phone and nothing needs it.
  public var canDelete: Bool {
    download.downloaded != nil && !isLargerChosen && !download.isInUse
  }

  /// Delete the larger model from the phone, unless it is needed.
  public func delete() { if canDelete { download.delete() } }

  /// Follow whether the phone is on Wi-Fi, and go on with a download that was asked for
  /// before the app was closed.
  public func start() { download.start() }

  /// Go on with a download that was cut off. Call it whenever the app comes to the
  /// foreground.
  public func returnedToForeground() { download.returnedToForeground() }

  private func keep(isLargerChosen: Bool) {
    self.isLargerChosen = isLargerChosen
    settings.set(
      isLargerChosen ? download.model.id.repository : builtIn.repository, forKey: Self.key)
  }
}
