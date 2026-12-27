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
        recordings: [id], question: question,
        explanation: "It is still being transcribed. Its audio and text will be removed from "
          + "Tamlil. This can't be undone.")
    case .finished:
      let lost = hasSummary ? "audio, transcript and summary" : "audio and transcript"
      return Dismissal(
        recordings: [id], question: question,
        explanation: "It isn't saved to the Library. Its \(lost) will be removed from Tamlil. "
          + "This can't be undone.")
    case .waiting, .failed, .cancelled, .interrupted: return nil
    }
  }
}

/// How a person is asked about dismissing what is not saved.
public struct Dismissal: Equatable, Sendable {
  /// The Unsaved Recordings that would be gone.
  public let recordings: Set<UnsavedRecording.ID>

  public let question: String

  /// What would be lost.
  public let explanation: String
}

extension Dismissal {
  /// Ask about dismissing all of `recordings` at once, or return `nil` if there are none.
  ///
  /// It asks even if there is no text to lose, since it takes several away in one go. As when
  /// one is dismissed by itself, one that is being transcribed counts as having a text.
  init?(ofAll recordings: [UnsavedRecording]) {
    guard let first = recordings.first else { return nil }
    self.recordings = Set(recordings.map(\.id))
    let textCount = recordings.count { $0.dismissal != nil }
    let lost: String
    if recordings.count == 1 {
      question = "Dismiss \(quoted(first.name))?"
      lost = textCount == 0 ? "Its audio" : "Its audio and text"
    } else {
      question = "Dismiss \(contentText(entries: recordings.count, folders: 0))?"
      switch textCount {
      case 0: lost = "Their audio"
      case 1: lost = "Their audio and 1 text"
      default: lost = "Their audio and \(textCount) texts"
      }
    }
    explanation = "\(lost) will be removed from Tamlil. This can't be undone."
  }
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

  /// The SHA-256 of the audio in hexadecimal, or empty in one that was not looked at because
  /// that may be what stopped the app.
  var audioDigest: String

  let audioFile: String
  var state: Entry.State
  var turn: Int?
  var includesTimestamps: Bool
  var length: TimeInterval?
  var openingLine: String?

  /// Whether the file could not be opened as audio when it was looked at.
  var isUnreadable: Bool

  /// Whether its audio has been looked at, without which its digest and its length are not
  /// known, nor whether it is audio at all.
  var isExamined: Bool { !audioDigest.isEmpty }

  var options: TranscriptionOptions {
    get { TranscriptionOptions(includesTimestamps: includesTimestamps) }
    set { includesTimestamps = newValue.includesTimestamps }
  }
}
