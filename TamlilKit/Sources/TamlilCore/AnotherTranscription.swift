import Foundation

/// Say what is being done about another Transcript of a Recording that has one already, made
/// with another speech model or with the same one.
///
/// None of it outlasts the app, and none of it touches the Transcript that is there.
public enum AnotherTranscription: Equatable, Sendable {
  case none

  /// It was asked for, and its turn in the Line has yet to come.
  case waiting

  /// It is running, and is this far, from 0 to 1.
  case running(Double)

  /// The last one asked for since the app was opened failed.
  case failed(TranscriptionFailure)

  /// Whether it is still to end without the person doing anything more.
  public var isUnderway: Bool {
    switch self {
    case .waiting, .running: true
    case .none, .failed: false
    }
  }

  /// What the page of the Recording says of it, if it is underway.
  public var standing: Standing? {
    switch self {
    case .waiting: .anotherWaiting
    case .running: .anotherRunning
    case .none, .failed: nil
    }
  }

  /// How far it is, if it is running.
  public var fraction: Double? { if case .running(let fraction) = self { fraction } else { nil } }
}

/// Describe a Transcript that a Recording has, without its text.
public struct TranscriptVersion: Equatable, Sendable, Identifiable {
  /// The speech model that made it.
  public let model: ModelID

  /// How long the Transcription took in seconds, or `nil` in one from before that was kept.
  public let timeTaken: TimeInterval?

  public var id: ModelID { model }

  /// How long that was, to the second, such as "took 38 sec" or "took 2:14 min", or `nil` if
  /// it is not known.
  public var timeTakenText: String? {
    guard let seconds = timeTaken?.rounded() else { return nil }
    if seconds < 60 { return "took \(lengthText(seconds))" }
    return "took \(Segment.timestamp(seconds))\u{A0}\(seconds < 3600 ? "min" : "hr")"
  }
}
