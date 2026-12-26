/// Write Summaries.
///
/// This is the seam between what Tamlil does with Summaries and the language model: an
/// engine supplies the real writer, and tests a scripted one.
public protocol SummaryWriter: Sendable {
  /// The model it writes with, for the Summaries to record.
  var model: ModelID { get }

  /// Write what `request` asks for, and return all of it.
  ///
  /// `report` receives the fraction of the text read so far, from 0 to 1, and may be
  /// called from anywhere. Cancelling the task stops the writing soon after.
  func write(
    _ request: SummaryRequest, reading report: @Sendable (Double) -> Void
  ) async throws -> String
}

/// Hold what a `SummaryWriter` is to summarize, and how.
public struct SummaryRequest: Equatable, Sendable {
  public let text: String
  public let template: SummaryTemplate

  /// What the person wrote of the text, for the writer to understand it by, or `nil`.
  public let description: String?

  /// Ask for `text` to be summarized by `template`.
  public init(text: String, template: SummaryTemplate, description: String? = nil) {
    self.text = text
    self.template = template
    self.description = description
  }

  /// All of it in the words that a model is given.
  public var prompt: String { template.prompt(for: text, description: description) }
}
