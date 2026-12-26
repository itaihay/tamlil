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

  /// One line of a Summary, without the mark that says what it is.
  public enum Block: Equatable, Sendable {
    case heading(String)

    /// One thing in a list.
    case item(String)

    case paragraph(String)
  }

  /// Its lines in order, as the template asks for them: a heading after `##`, and a thing
  /// in a list after `-`.
  public var blocks: [Block] {
    text.split(whereSeparator: \.isNewline).compactMap { line in
      let line = line.trimmingCharacters(in: .whitespaces)
      guard !line.isEmpty else { return nil }
      let parts = line.split(separator: " ", maxSplits: 1)
      guard parts.count == 2 else { return .paragraph(line) }
      let rest = parts[1].trimmingCharacters(in: .whitespaces)
      if parts[0].allSatisfy({ $0 == "#" }) { return .heading(rest) }
      return ["-", "*", "•"].contains(parts[0]) ? .item(rest) : .paragraph(line)
    }
  }

  /// All of it for another app, which would show the marks of a heading as they are.
  public var plainText: String {
    var lines: [String] = []
    for block in blocks {
      switch block {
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
