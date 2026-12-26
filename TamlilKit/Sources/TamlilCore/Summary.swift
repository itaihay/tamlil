import Foundation

/// Hold a short text written from a Transcript, with what made it.
public struct Summary: Equatable, Sendable {
  public let text: String

  /// The language model that wrote it.
  public let model: ModelID

  /// The `SummaryTemplate.id` of the template it was written by.
  public let template: String

  /// What the person wrote of the Recording when they asked for it, if anything.
  public let description: String?

  public let dateMade: Date
}

/// Say what is being done about the Summary of an Entry, whether or not it has one.
public enum SummaryStage: Equatable, Sendable {
  case idle

  /// One is being made, for which this fraction of the text has been read.
  case making(Double)

  /// The last one asked for since the app was opened did not come about.
  case ended(SummaryFailure)
}

/// Why no Summary came about, in the words shown for it.
public enum SummaryFailure: Error, Equatable, CaseIterable, Sendable {
  /// The person stopped it.
  case cancelled

  /// The model gave no text.
  case notWritten

  /// It could not be written to disk.
  case notSaved

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .cancelled: "The summary was cancelled."
    case .notWritten: "The summary couldn't be written. Try again."
    case .notSaved: "The summary couldn't be saved. Check that there is enough free space."
    }
  }
}
