import Foundation
import os

/// What a Transcription comes to: the Transcript, and what became of its Speaker Detection.
public struct Transcribed: Equatable, Sendable {
  public let transcript: Transcript

  /// Who was heard, or `nil` if that was not asked for or there was no speech.
  public let speakers: Speakers?

  /// How a Speaker Detection that ran to its end went. It never costs the Transcript.
  public enum Speakers: Equatable, Sendable {
    case found(Labelling)
    case failed
  }

  /// Hold the `transcript`, and the `speakers` in it if they were to be detected.
  public init(_ transcript: Transcript, speakers: Speakers? = nil) {
    self.transcript = transcript
    self.speakers = speakers
  }
}

/// Where Speaker Detection stands for a Recording that has its Transcript, apart from where its
/// Transcription stands.
///
/// The raw values are what is written to disk, so a case may be added but never renamed.
public enum SpeakerState: String, Codable, Sendable {
  /// It was asked for on a finished Transcript, and has yet to be given its turn.
  case waiting
  case detecting
  /// It has a Labelling.
  case done
  case failed
  /// The person stopped it.
  case cancelled
  /// The app was closed, or crashed, in the middle of it, or the system ended it in the
  /// background.
  case interrupted

  /// Whether it is still to come or still going, and will end without the person doing anything
  /// more.
  public var isUnderway: Bool { self == .waiting || self == .detecting }

  /// Whether it ended without a Labelling, and so can be asked for again.
  var canBeTriedAgain: Bool {
    switch self {
    case .failed, .cancelled, .interrupted: true
    case .waiting, .detecting, .done: false
    }
  }

  /// What the page says of it above the Transcript, or `nil` if there is nothing to say: the
  /// labels are there, or the person knows that they stopped it.
  public var standing: Standing? {
    switch self {
    case .waiting: .waitingForSpeakers
    case .detecting: .detectingSpeakers
    case .failed, .interrupted: .speakersNotDetected
    case .done, .cancelled: nil
    }
  }
}

/// Say whether a Transcription is to end with Speaker Detection.
///
/// The person may change their mind until it comes to that, by adding a file that was shared
/// before with other options, so whoever runs it reads this when it is time.
public final class SpeakerRequest: Sendable {
  private let isWanted: OSAllocatedUnfairLock<Bool>

  /// Ask for Speakers to be detected if `isOn`.
  public init(isOn: Bool = false) { isWanted = OSAllocatedUnfairLock(initialState: isOn) }

  public var isOn: Bool {
    get { isWanted.withLock { $0 } }
    set { isWanted.withLock { $0 = newValue } }
  }
}

/// Make one fraction of how far the text is and how far Speaker Detection is after it, which
/// never goes back and is 1 only when both are done.
struct CombinedProgress {
  /// How much of the time Speaker Detection takes of the two together. On a computer it was six
  /// times that of the text, and #49 measures it on the phone.
  static let shareOfDetection = 0.85

  /// How much of the bar is for Speaker Detection where that is to follow.
  private let share: Double

  /// What was last shown.
  private(set) var fraction = 0.0

  /// Whether Speakers were to be detected by then, if anything was shown, and from where on that
  /// has been so.
  private var detects: Bool?
  private var origin = (done: 0.0, fraction: 0.0)

  /// Begin at 0. With `hasText` there is no text to recognize, and Speaker Detection is all of it.
  init(hasText: Bool = false) { share = hasText ? 1 : Self.shareOfDetection }

  /// Take in that `text` of the Transcription is done and, if Speaker Detection is to follow,
  /// `detection` of that. Both are from 0 to 1.
  ///
  /// If it has only now been decided whether it is to follow, what is left of the bar is given to
  /// what is left of the work.
  mutating func advance(text: Double, detection: Double = 0, detects: Bool) -> Double {
    func done(_ detects: Bool) -> Double {
      detects ? (1 - share) * text + share * detection : text
    }
    if let before = self.detects, before != detects { origin = (done(detects), fraction) }
    self.detects = detects
    let left = 1 - origin.done
    let part = left > 0 ? (done(detects) - origin.done) / left : 1
    fraction = max(fraction, min(origin.fraction + (1 - origin.fraction) * part, 1))
    return fraction
  }
}

/// Detect the Speakers of a Recording with an engine, one Stretch after another.
struct SpeakerDetector {
  /// The engine heard nobody, although words were recognized.
  struct NobodyHeard: Error {}

  /// There is no engine to ask.
  struct NoEngine: Error {}

  let engine: (any SpeakerEngine)?

  /// How long a Stretch is, in seconds.
  let stretchLength: TimeInterval

  /// Return who talks when in `recording`.
  ///
  /// `report` is given how much of it is done, from 0 to 1: with every Stretch, and within one as
  /// often as the engine says.
  ///
  /// - Throws: `CancellationError` when the task is cancelled, though perhaps only once the
  ///   engine is done with the Stretch in hand. Any other error means that the Speakers could not
  ///   be detected.
  func labelling(
    of recording: URL, reporting report: @escaping @Sendable (Double) -> Void
  ) async throws -> Labelling {
    guard let engine else { throw NoEngine() }
    var reader = try StretchReader(recording: recording, length: stretchLength)
    var voices: [HeardVoice] = []
    // The turns of each Stretch, whose voices are places among all the `voices`.
    var turns: [[SpeakerTurn]] = []
    while let stretch = try reader.nextStretch() {
      if !turns.isEmpty { report(stretch.progress(0)) }
      let heard = try await engine.voices(in: stretch.samples) { report(stretch.progress($0)) }
      try Task.checkCancellation()

      let first = voices.count
      voices += heard.embeddings.enumerated().map { voice, embedding in
        HeardVoice(
          stretch: turns.count, embedding: embedding,
          speech: heard.turns.reduce(0) { $0 + ($1.voice == voice ? $1.end - $1.start : 0) })
      }
      turns.append(
        heard.turns.map {
          SpeakerTurn(
            start: stretch.start + $0.start, end: stretch.start + $0.end, voice: first + $0.voice)
        })
    }
    guard turns.contains(where: { !$0.isEmpty }) else { throw NobodyHeard() }

    let speakers = VoiceMatching.speakers(of: voices)
    return Labelling(
      models: engine.models,
      turns: Self.joined(
        turns.map { turns in
          turns.map { SpeakerTurn(start: $0.start, end: $0.end, voice: speakers[$0.voice]) }
        }))
  }

  /// Return the turns of all the `stretches`, in which one that a Stretch ended in the middle of is
  /// whole again.
  ///
  /// The engine does not end a turn at a short pause, and neither does this.
  private static func joined(_ stretches: [[SpeakerTurn]]) -> [SpeakerTurn] {
    var joined: [SpeakerTurn] = []
    // The latest turn of each voice, by its place in those, and the Stretch it ends in.
    var latest: [Int: (place: Int, stretch: Int)] = [:]
    for (stretch, turns) in stretches.enumerated() {
      for turn in turns {
        if let last = latest[turn.voice], last.stretch == stretch - 1,
          turn.start - joined[last.place].end < Conversation.shortestChange
        {
          let start = joined[last.place].start
          joined[last.place] = SpeakerTurn(
            start: start, end: max(joined[last.place].end, turn.end), voice: turn.voice)
          latest[turn.voice] = (last.place, stretch)
        } else {
          latest[turn.voice] = (joined.count, stretch)
          joined.append(turn)
        }
      }
    }
    return joined
  }
}
