/// Perform the **Summarize Text** Action: write the Summary of the text a shortcut hands
/// over, and return it as text. It keeps nothing in the Library.
///
/// It is the Action's whole behaviour, apart from the App Intent, as
/// `TranscribeRecordingAction` is of the other one.
public struct SummarizeTextAction<R: Recognizer & Sendable>: Sendable {
  private let line: Line<R>
  private let writer: @MainActor @Sendable () -> (any SummaryWriter)?

  /// Create an Action whose Summaries are made in `line`, which has to be the one the rest
  /// of the app uses.
  ///
  /// `writer` returns what writes them, or `nil` while the model is not on the phone.
  public init(
    line: Line<R>, writer: @escaping @MainActor @Sendable () -> (any SummaryWriter)?
  ) {
    self.line = line
    self.writer = writer
  }

  /// Return the Summary of `text`, made next in the Line. `description` is what the text
  /// is, for the writer to understand it by, and may be blank.
  ///
  /// `report` is given how much of the work is done, from 0 to 1, throughout, which the
  /// system asks of a long-running intent (ADR 0001).
  ///
  /// - Throws: `CancellationError` when the shortcut is stopped, and otherwise the
  ///   `SummaryFailure` that tells why there is none.
  public func summary(
    of text: String, description: String?,
    reporting report: @Sendable (Double) -> Void = { _ in }
  ) async throws -> String {
    guard text.contains(where: { !$0.isWhitespace }) else { throw SummaryFailure.noText }
    guard let writer = await writer() else { throw SummaryFailure.modelMissing }
    let request = SummaryRequest(summarizing: text, description: description)
    let work = await line.summarize(request, with: writer, .next, for: .shortcut)
    for await update in work.updates { report(update.fraction) }
    let ending = await work.ending
    if case .cancelled = ending { throw CancellationError() }
    return try Summary.made(by: writer.model, for: request, ending: ending).get().plainText
  }
}
