import Foundation

/// Write Summaries.
///
/// This is the seam between what Tamlil does with Summaries and the language model: an
/// engine supplies the real writer, and tests a scripted one.
public protocol SummaryWriter: Sendable {
  /// The model it writes with, for the Summaries to record.
  var model: ModelID { get }

  /// What it writes by, since a wording that suits one model may not suit another.
  var templates: SummaryTemplates { get }

  /// Say whether it can read all of `request` at once and has room left to write.
  func canRead(_ request: SummaryRequest) async throws -> Bool

  /// Write what `request` asks for, and return all of it.
  ///
  /// `report` is told how far it is, and may be called from anywhere. Cancelling the task
  /// stops the writing soon after.
  ///
  /// - Throws: A `SummaryFailure` if there is one that tells the person more than that the
  ///   Summary could not be written.
  func write(
    _ request: SummaryRequest, following report: @escaping @Sendable (WriterUpdate) -> Void
  ) async throws -> String

  /// Let go of the model and the memory it takes. It is loaded again when it is needed.
  func release() async
}

/// Describe how far a writer has got with one request.
public struct WriterUpdate: Equatable, Sendable {
  /// How much of the text it has read, from 0 to 1.
  public let fractionRead: Double

  /// All it has written so far.
  public let text: String

  /// Describe a writer that has read `fractionRead` of the text and written `text`.
  public init(fractionRead: Double, text: String = "") {
    self.fractionRead = fractionRead
    self.text = text
  }
}

/// Hold what a `SummaryWriter` is to write about, and how.
public struct SummaryRequest: Equatable, Sendable {
  public let text: String
  public let template: SummaryTemplate

  /// What the person wrote of the text, for the writer to understand it by, or `nil`.
  public let description: String?

  /// The most words it may write.
  public let wordLimit: Int

  /// Ask for a text to be written about `text` by `template`, helped by what the person
  /// wrote of it in `description`, which may be blank.
  public init(text: String, template: SummaryTemplate, description: String? = nil) {
    self.init(text: text, template: template, description: description, lengthOf: text)
  }

  /// Ask for a Summary of a Transcript with these `lines` by `template`, helped by `description`
  /// in the same way. Each line that has a Speaker is led by what they are called.
  init(summarizing lines: [SpokenLine], by template: SummaryTemplate, description: String?) {
    self.init(
      text: lines.text(includingTimestamps: false), template: template, description: description,
      lengthOf: lines.spokenText)
  }

  /// Ask for the same, with as many words as a Summary of `measured` may have.
  private init(
    text: String, template: SummaryTemplate, description: String?, lengthOf measured: String
  ) {
    let description = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.init(
      text: text, template: template, description: description.isEmpty ? nil : description,
      wordLimit: template.length.limit(for: measured))
  }

  private init(text: String, template: SummaryTemplate, description: String?, wordLimit: Int) {
    self.text = text
    self.template = template
    self.description = description
    self.wordLimit = wordLimit
  }

  /// Ask for the same with `notes` in place of the text they were made of, whose length
  /// still decides how much may be written.
  func reading(_ notes: String) -> SummaryRequest {
    SummaryRequest(
      text: notes, template: template, description: description, wordLimit: wordLimit)
  }

  /// All of it in the words that a model is given.
  public var prompt: String {
    template.prompt(for: text, description: description, wordLimit: wordLimit)
  }
}
