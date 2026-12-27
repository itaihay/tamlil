import Foundation

/// Perform the **Summarize Text** Action: write the Summary of a text that a shortcut hands
/// over, and return it as text. Nothing of it is kept in the Library.
///
/// It is the Action's whole behaviour, apart from the App Intent, as
/// `TranscribeRecordingAction` is of the other one.
public struct SummarizeTextAction<R: Recognizer & Sendable>: Sendable {
  private let line: Line<R>
  private let writer: any SummaryWriter
  private let model: ModelDownload

  /// Create an Action whose Summaries are written by `writer` in `line`, which has to be the
  /// one the rest of the app uses.
  ///
  /// `model` is the download of what `writer` writes with. It is only looked at, and never
  /// started.
  public init(line: Line<R>, writer: any SummaryWriter, model: ModelDownload) {
    self.line = line
    self.writer = writer
    self.model = model
  }

  /// Return the Summary of `text`, made next in the Line, as plain text. `description` is
  /// what the text is, for the writer to understand it by, and may be blank.
  ///
  /// `report` is given how much is done, from 0 to 1, throughout, also while the Action waits
  /// its turn. Its caller relays that to the system, which ends a long-running intent that
  /// goes quiet (ADR 0001).
  ///
  /// - Throws: `CancellationError` when the shortcut is stopped, and otherwise the
  ///   `SummaryFailure` that says why there is no Summary.
  public func summary(
    of text: String, description: String?,
    reporting report: @escaping @Sendable (Double) -> Void = { _ in }
  ) async throws -> String {
    guard text.contains(where: { !$0.isWhitespace }) else { throw SummaryFailure.noText }
    // An earlier version of the model will do while the next one is on its way.
    guard await model.downloaded != nil else { throw SummaryFailure.modelMissing }

    let request = SummaryRequest(text: text, template: .current, description: description)
    let work = await ask(for: request, reporting: report)
    for await update in work.updates {
      let waited = await work.waited
      report(waited + (1 - waited) * update.fraction)
    }

    switch await work.ending {
    case .finished(let written):
      let summary = Summary.plainText(of: written)
      guard !summary.isEmpty else { throw SummaryFailure.notWritten }
      return summary
    case .cancelled: throw CancellationError()
    case .failed(let failure): throw failure
    }
  }

  /// Put the work in the Line, and have its wait reported from the start.
  @MainActor private func ask(
    for request: SummaryRequest, reporting report: @escaping @Sendable (Double) -> Void
  ) -> SummaryWork {
    let work = line.summarize(request, with: writer, .next, for: .shortcut)
    work.onWait = report
    return work
  }
}
