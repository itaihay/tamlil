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
  public let speakers: SpeakerState?
  public let progress: Double
  public let liveText: LiveText
  public let options: TranscriptionOptions
  public let hasSummary: Bool
  public let summaryStage: SummaryStage
  public let shownModel: ModelID?
  public let anotherTranscription: AnotherTranscription
  public let anotherTranscriptCount: Int
  public let tags: [Tag]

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
        scope: .one(id), counted: [id], question: question,
        explanation: "It is still being transcribed. Its audio and text will be removed from "
          + "Tamlil. This can't be undone.")
    case .finished:
      let lost = hasSummary ? "audio, transcript and summary" : "audio and transcript"
      return Dismissal(
        scope: .one(id), counted: [id], question: question,
        explanation: "It isn't saved to the Library. Its \(lost) will be removed from Tamlil. "
          + "This can't be undone.")
    case .notStarted, .waiting, .failed, .cancelled, .interrupted: return nil
    }
  }
}

/// How a person is asked about dismissing what is not saved.
public struct Dismissal: Equatable, Sendable {
  /// What the person asked to have dismissed.
  public enum Scope: Equatable, Sendable {
    case one(UnsavedRecording.ID)
    /// Every Unsaved Recording there was.
    case all(Set<UnsavedRecording.ID>)
  }

  public let scope: Scope

  /// Those whose text the question counts among what would be lost.
  fileprivate let counted: Set<UnsavedRecording.ID>

  public let question: String

  /// What would be lost.
  public let explanation: String

  /// The Unsaved Recordings that would be gone.
  public var recordings: Set<UnsavedRecording.ID> {
    switch scope {
    case .one(let id): [id]
    case .all(let ids): ids
    }
  }

  /// Whether the person can still be asked this when `current` are the Unsaved Recordings there
  /// are.
  ///
  /// They cannot once what they were asked about is not what there is, or when one has got its
  /// Transcript that the question did not count. The next in the Line starting is no reason to
  /// take the question away from them.
  public func holds(for current: [UnsavedRecording]) -> Bool {
    let there = Set(current.map(\.id))
    let isAboutWhatThereIs =
      switch scope {
      case .one(let id): there.contains(id)
      case .all(let ids): there == ids
      }
    return isAboutWhatThereIs
      && !current.contains {
        recordings.contains($0.id) && $0.state == .finished && !counted.contains($0.id)
      }
  }
}

extension Dismissal {
  /// Ask about dismissing all of `recordings` at once, or return `nil` if there are none.
  ///
  /// It asks even if there is no text to lose, since it takes several away in one go. As when
  /// one is dismissed by itself, one that is being transcribed counts as having a text.
  init?(ofAll recordings: [UnsavedRecording]) {
    guard let first = recordings.first else { return nil }
    scope = .all(Set(recordings.map(\.id)))
    counted = Set(recordings.filter { $0.dismissal != nil }.map(\.id))
    let textCount = counted.count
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
  /// 2 added `detectsSpeakers`, `includesSpeakers` and `speakers`, 3 `tags`, and 4 the state
  /// `notStarted` and `speakerLimit`.
  static let currentFormat = 4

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
  var shownModel: ModelID?

  /// Whether the file could not be opened as audio when it was looked at.
  var isUnreadable: Bool

  /// Whether its audio has been looked at, without which its digest and its length are not
  /// known, nor whether it is audio at all.
  var isExamined: Bool { !audioDigest.isEmpty }

  /// Whether Speakers are detected after its text, or `nil` in one from before they could be.
  var detectsSpeakers: Bool?

  /// Whether the Transcript is shown with its Speakers, or `nil` in one from before it had any.
  var includesSpeakers: Bool?

  var speakers: SpeakerState?

  /// How many Speakers there are to be at most, or `nil` for Automatic.
  var speakerLimit: Int?

  /// Its Tags in order, or `nil` in one from before it could have any.
  var tags: [Tag]?

  var options: TranscriptionOptions {
    get {
      TranscriptionOptions(
        includesTimestamps: includesTimestamps, detectsSpeakers: detectsSpeakers ?? false,
        includesSpeakers: includesSpeakers ?? true, speakerLimit: speakerLimit)
    }
    set {
      includesTimestamps = newValue.includesTimestamps
      detectsSpeakers = newValue.detectsSpeakers
      includesSpeakers = newValue.includesSpeakers
      speakerLimit = newValue.effectiveSpeakerLimit
    }
  }
}
