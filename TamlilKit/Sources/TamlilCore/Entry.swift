import Foundation

/// Hold one Recording's place in the Library, as the screens present it.
public struct Entry: Identifiable, Equatable, Sendable {
  /// Where the Transcription of an Entry stands.
  ///
  /// The raw values are what the Library writes to disk, so a case may be
  /// added but never renamed.
  public enum State: String, Codable, Sendable {
    /// It has yet to be given its turn.
    case waiting
    case transcribing
    /// It has a Transcript, though perhaps one with no speech in it.
    case finished
    case failed
    /// The person stopped it, before or after it was given its turn.
    case cancelled
    /// The app was closed, or crashed, in the middle of it, or the system ended
    /// it in the background.
    case interrupted

    /// Whether the Transcription is still to come or still running, and will
    /// end without the person doing anything more.
    var isUnderway: Bool { self == .waiting || self == .transcribing }

    /// Whether the Transcription ended without a Transcript, and so can be
    /// tried again.
    var canBeTriedAgain: Bool {
      switch self {
      case .failed, .cancelled, .interrupted: true
      case .waiting, .transcribing, .finished: false
      }
    }
  }

  public let id: UUID

  /// What the person calls it, which is at first what `firstName(for:)` says.
  /// Two Entries may have the same name.
  public let name: String

  public let dateAdded: Date

  /// How long its Recording is in seconds, or `nil` if that is not known: the audio
  /// could not be read, or has yet to be, in an Entry saved before lengths were kept.
  public let length: TimeInterval?

  /// The first words of its Transcript, more than fit on one line of a list, or `nil`
  /// while it has none, when nothing was said in it, or until they have been read in
  /// an Entry saved before they were kept.
  public let openingLine: String?

  public let state: State

  /// The fraction of the Recording processed so far, from 0 to 1, which means
  /// something only while the state is `transcribing`.
  public let progress: Double

  /// The text recognized so far, which is empty unless the state is
  /// `transcribing`.
  public let liveText: LiveText

  /// What the person chose for its Transcription and its Transcript.
  public let options: TranscriptionOptions

  /// The Tags the person put on it, in order.
  public let tags: [Tag]

  /// Whether it has a Summary, which `Library.summary(of:)` reads.
  public let hasSummary: Bool

  /// What is being done about its Summary, apart from where its Transcription stands.
  public let summaryStage: SummaryStage

  /// The words for where its Transcription stands, or `nil` once it is finished,
  /// which is nothing to look at.
  public var stateText: String? {
    switch state {
    case .waiting: "Waiting"
    case .transcribing: "Running \(progressText)"
    case .finished: nil
    case .failed: "Failed"
    case .cancelled: "Cancelled"
    case .interrupted: "Interrupted"
    }
  }

  /// The words for what is being done about its Summary or why it did not come about, or `nil`
  /// when there is nothing to say. The person knows of one that they cancelled.
  public var summaryText: String? {
    switch summaryStage {
    case .waiting: "Waiting to be summarized"
    case .making(let update): "Summarizing \(percentageText(update.fraction))"
    case .ended(.interrupted): "Summary interrupted"
    case .ended(.notWritten), .ended(.notSaved), .ended(.noText), .ended(.modelMissing):
      "Summary failed"
    case .idle, .ended(.cancelled): nil
    }
  }

  /// When it was added and, if that is known, how long it is, with `folderName` if that is to
  /// be said too. `now` decides what today is.
  public func addedText(in folderName: String? = nil, now: Date) -> String {
    TamlilCore.addedText(dateAdded, length: length, folderName: folderName, now: now)
  }

  /// Its `progress` as a percentage.
  public var progressText: String { percentageText(progress) }

  /// Return the name an Entry for `recording` has until the person renames it:
  /// that of the file, without its extension.
  public static func firstName(for recording: URL) -> String {
    recording.deletingPathExtension().lastPathComponent
  }

  /// Whether its Transcription is still to come or still running, and will
  /// end without the person doing anything more.
  public var isUnderway: Bool { state.isUnderway }

  /// Whether a Summary can be made of it: it has a Transcript, with speech in it.
  public var canBeSummarized: Bool { state == .finished && openingLine != nil }

  /// Whether its Transcription ended without a Transcript, and so can be
  /// tried again.
  public var canBeTriedAgain: Bool { state.canBeTriedAgain }
}

/// What came of adding a Recording to the Library.
public enum Addition: Equatable, Sendable {
  /// It was saved under this new Entry.
  case added(Entry)

  /// The same audio already has this Entry, perhaps under another name, and
  /// nothing was saved.
  case alreadySaved(Entry)

  /// It could not be added, and nothing was saved.
  case failed(AdditionFailure)
}

/// Why a Recording could not be added to the Library, in the words shown for it.
public enum AdditionFailure: Error, Equatable, Sendable {
  /// The file is not audio that Tamlil can read.
  case unreadableRecording

  /// The file could not be copied into the Library.
  case notSaved

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .unreadableRecording: TranscriptionFailure.unreadableRecording.message
    case .notSaved: "It couldn't be copied. Check that there is enough free space."
    }
  }
}

/// Hold what there is to tell of a file before anything is asked about it or saved.
public struct ExaminedFile: Equatable, Sendable {
  /// How long its Recording is in seconds, or `nil` if the file does not tell.
  public let length: TimeInterval?

  /// How large it is in bytes, or `nil` if that cannot be found out.
  public let size: Int?

  /// The Entry that already holds the same audio, perhaps under another name.
  public let existing: Entry?

  /// Its length and its size, as far as they are known: "42 min · 19.6 MB".
  public var detailsText: String {
    [length.map(lengthText), size.map(sizeText)].compactMap(\.self).joined(
      separator: detailSeparator)
  }
}
