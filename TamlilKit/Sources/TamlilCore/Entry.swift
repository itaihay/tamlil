import Foundation

/// Hold one Recording's place in the Library, as the screens present it.
public struct Entry: KeptRecording, Equatable {
  /// Where the Transcription of an Entry stands, or that of an Unsaved Recording.
  ///
  /// The raw values are what is written to disk, so a case may be
  /// added but never renamed.
  public enum State: String, Codable, Sendable {
    /// Nobody has asked for its Transcription yet, as with a Recording that was shared and whose
    /// options are still to be chosen. It has no place in the Line.
    case notStarted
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
    /// tried again. One that is not started is asked for with its options instead.
    var canBeTriedAgain: Bool {
      switch self {
      case .failed, .cancelled, .interrupted: true
      case .notStarted, .waiting, .transcribing, .finished: false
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

  public let speakers: SpeakerState?

  /// How much of its Transcription is done, from 0 to 1, with Speaker Detection if
  /// that is a part of it. It means something only while `isRunning`.
  public let progress: Double

  /// The text recognized so far, which is empty unless the state is
  /// `transcribing`.
  public let liveText: LiveText

  /// What the person chose for its Transcription and its Transcript, which means nothing before
  /// that is started.
  public let options: TranscriptionOptions

  /// The Tags the person put on it, in order.
  public let tags: [Tag]

  /// Whether it has a Summary, which `Library.summary(of:)` reads.
  public let hasSummary: Bool

  /// What is being done about its Summary, apart from where its Transcription stands.
  public let summaryStage: SummaryStage

  public let shownModel: ModelID?
  public let anotherTranscription: AnotherTranscription
  public let anotherTranscriptCount: Int

  public var standing: Standing? { state.standing }

  public var canBeTriedAgain: Bool { state.canBeTriedAgain }

  /// Whether its Speakers can be detected from now on: words were recognized in it, and that was
  /// not asked for yet or did not come about. While it is transcribed again
  /// that has to end first, or two would be at work on one Recording.
  public var canDetectSpeakers: Bool {
    canDetectSpeakersAgain && speakers?.canBeTriedAgain != false
  }

  /// Whether nothing is in the way of detecting them again, if it has a Labelling whose number of
  /// Speakers can't be chosen without that: neither this nor another Transcription is under way.
  public var canDetectSpeakersAgain: Bool {
    state == .finished && openingLine != nil && speakers?.isUnderway != true
      && !anotherTranscription.isUnderway
  }

  /// Return the name an Entry for `recording` has until the person renames it:
  /// that of the file, without its extension.
  public static func firstName(for recording: URL) -> String {
    recording.deletingPathExtension().lastPathComponent
  }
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

  /// The SHA-256 of the file in hexadecimal, by which it is looked for again.
  let digest: String

  /// Its length and its size, as far as they are known: "42 min · 19.6 MB".
  public var detailsText: String {
    [length.map(lengthText), size.map(sizeText)].compactMap(\.self).joined(
      separator: detailSeparator)
  }
}
