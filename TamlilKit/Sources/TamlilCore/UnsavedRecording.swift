import Foundation

/// Hold one Recording that was shared to Tamlil and that the person has neither saved nor
/// dismissed yet, as the screens present it.
///
/// Its id is that of the Entry it becomes once it is saved.
public struct UnsavedRecording: KeptRecording, Equatable {
  public let id: UUID

  /// The name of its file, without the extension.
  public let name: String

  public let dateAdded: Date
  public let length: TimeInterval?
  public let openingLine: String?
  public let state: Entry.State
  public let progress: Double
  public let liveText: LiveText
  public let options: TranscriptionOptions
  public let hasSummary: Bool
  public let summaryStage: SummaryStage

  /// Whether its file is not audio that Tamlil can read, which leaves nothing to do with it
  /// but to dismiss it.
  public let isUnreadable: Bool

  public var standing: Standing? { isUnreadable ? .unreadable : state.standing }

  public var canBeTriedAgain: Bool { !isUnreadable && state.canBeTriedAgain }

  /// Whether it can be saved, which does not depend on where its Transcription stands.
  public var canBeSaved: Bool { !isUnreadable }

  /// What the person is asked before it is dismissed, or `nil` if it can go without a
  /// question, because there is no text to lose.
  public var dismissal: Dismissal? {
    let question = "Dismiss \(quoted(name))?"
    switch state {
    case .transcribing:
      return Dismissal(
        question: question,
        explanation: "It is still being transcribed. Its audio and text will be removed from "
          + "Tamlil. This can't be undone.")
    case .finished:
      let lost = hasSummary ? "audio, transcript and summary" : "audio and transcript"
      return Dismissal(
        question: question,
        explanation: "It isn't saved to the Library. Its \(lost) will be removed from Tamlil. "
          + "This can't be undone.")
    case .waiting, .failed, .cancelled, .interrupted: return nil
    }
  }
}

/// How a person is asked about dismissing what is not saved.
public struct Dismissal: Equatable, Sendable {
  public let question: String

  /// What would be lost.
  public let explanation: String
}

/// Hold what is written to disk about one Unsaved Recording, beside its audio.
///
/// Later versions of Tamlil read what this one writes, so a change to these
/// fields has to raise `currentFormat` and keep the older ones readable.
struct UnsavedDetails: RecordingDetails {
  static let currentFormat = 1

  var formatVersion = currentFormat
  let name: String

  /// When it arrived.
  let dateAdded: Date

  let audioDigest: String
  let audioFile: String
  var state: Entry.State
  var turn: Int?
  var includesTimestamps: Bool
  let length: TimeInterval?
  var openingLine: String?

  /// Whether the file could not be opened as audio when it arrived.
  let isUnreadable: Bool

  var options: TranscriptionOptions {
    get { TranscriptionOptions(includesTimestamps: includesTimestamps) }
    set { includesTimestamps = newValue.includesTimestamps }
  }
}
