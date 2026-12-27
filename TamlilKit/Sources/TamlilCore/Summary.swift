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

  /// Hold `text`, with what made it.
  public init(
    text: String, model: ModelID, template: String, description: String?, dateMade: Date
  ) {
    self.text = text
    self.model = model
    self.template = template
    self.description = description
    self.dateMade = dateMade
  }

  /// Return the Summary that `model` was asked for by `request`, or why there is none, now
  /// that the work on it has ended.
  static func made(
    by model: ModelID, for request: SummaryRequest, ending: SummaryWork.Ending
  ) -> Result<Summary, SummaryFailure> {
    switch ending {
    case .cancelled: return .failure(.cancelled)
    case .failed(let failure): return .failure(failure)
    case .finished(let text):
      let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else { return .failure(.notWritten) }
      return .success(
        Summary(
          text: text, model: model, template: request.template.id,
          description: request.description, dateMade: Date()))
    }
  }

  /// One line of a Summary, without the mark that says what it is.
  public enum Element: Equatable, Sendable {
    case heading(String)

    /// One thing in a list.
    case item(String)

    case paragraph(String)

    public var text: String {
      switch self {
      case .heading(let text), .item(let text), .paragraph(let text): text
      }
    }
  }

  /// Its lines in order, as the template asks for them: a heading after `##`, and a thing
  /// in a list after `-`.
  public var elements: [Element] { Self.elements(of: text) }

  /// Take apart `text`, which may be a Summary that is still being written.
  public static func elements(of text: String) -> [Element] {
    text.split(whereSeparator: \.isNewline).compactMap { line in
      let line = line.trimmingCharacters(in: .whitespaces)
      guard !line.isEmpty else { return nil }
      let parts = line.split(separator: " ", maxSplits: 1)
      let isHeading = parts[0].allSatisfy { $0 == "#" }
      guard isHeading || ["-", "*", "•"].contains(parts[0]) else { return .paragraph(line) }
      // What the mark is of may not be written yet.
      guard parts.count == 2 else { return nil }
      let rest = parts[1].trimmingCharacters(in: .whitespaces)
      return isHeading ? .heading(rest) : .item(rest)
    }
  }

  /// All of it for another app, which would show the marks of a heading as they are.
  public var plainText: String { Self.plainText(of: text) }

  /// Return what `plainText` is of a Summary that says `text`.
  static func plainText(of text: String) -> String {
    var lines: [String] = []
    for element in elements(of: text) {
      switch element {
      case .heading(let text):
        if !lines.isEmpty { lines.append("") }
        lines.append(text)
      case .item(let text): lines.append("- \(text)")
      case .paragraph(let text): lines.append(text)
      }
    }
    return lines.joined(separator: "\n")
  }
}

/// Say what is being done about the Summary of an Entry, whether or not it has one.
///
/// None of it outlasts the app: a Summary that is not finished by then was never asked for.
public enum SummaryStage: Equatable, Sendable {
  case idle

  /// One was asked for, whose turn in the Line has yet to come.
  case waiting

  /// One is being made, and is this far.
  case making(SummaryUpdate)

  /// The last one asked for since the app was opened did not come about.
  case ended(SummaryFailure)

  /// Whether a Summary is still to come without the person doing anything more.
  public var isUnderway: Bool {
    switch self {
    case .waiting, .making: true
    case .idle, .ended: false
    }
  }
}

/// Why no Summary came about, in the words shown for it.
public enum SummaryFailure: LineFailure, Equatable, CaseIterable, Sendable {
  /// The person stopped it.
  case cancelled

  /// The system ended it in the background.
  case interrupted

  /// The model could not be loaded, as when there is too little memory for it.
  case modelNotLoaded

  /// The model gave no text.
  case notWritten

  /// It could not be written to disk.
  case notSaved

  /// A shortcut handed over no text, or blank text.
  case noText

  /// A shortcut asked for it while the model was not on the phone.
  case modelMissing

  /// The sentence shown to the person for this failure.
  public var message: String {
    switch self {
    case .cancelled: "The summary was cancelled."
    case .interrupted: "The summary was interrupted. Try again."
    case .modelNotLoaded:
      "The summary model couldn't be loaded. Try again, or choose the other model in Settings."
    case .notWritten: "The summary couldn't be written. Try again."
    case .notSaved: "The summary couldn't be saved. Check that there is enough free space."
    case .noText: "There is no text to summarize."
    case .modelMissing:
      "The summary model isn't on this iPhone. Open Tamlil to download it."
    }
  }
}
