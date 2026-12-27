// Without a writer it could only fail, and the app hides Summaries too. To be offered in
// every build once the downloaded model writes them (#93), as `SharedLibrary.writer`.
#if DEBUG
  import AppIntents
  import TamlilCore
  import TamlilEngine
  import os

  /// Offer Shortcuts the **Summarize Text** Action: a shortcut hands it any text, such as
  /// what **Transcribe Recording** returned, and receives its Summary as text.
  ///
  /// It runs as long as it takes, by the same means as `TranscribeRecordingIntent` and at the
  /// same price, which is reporting progress throughout. What it does is in
  /// `SummarizeTextAction`.
  struct SummarizeTextIntent: AppIntent, LongRunningIntent, CancellableIntent {
    static let title: LocalizedStringResource = "Summarize Text"

    static let description = IntentDescription(
      "Write a short Hebrew summary of a text on this phone.",
      categoryName: "Summaries",
      resultValueName: "Summary")

    static let supportedModes: IntentModes = .background

    /// Run in the app itself, for the reason `TranscribeRecordingIntent` gives.
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String

    @Parameter(
      title: "What It Is",
      description: "Such as a budget meeting with Dana. It helps to get names and terms right.")
    var about: String?

    /// Read the Action as a sentence about its text, with what the text is below it, since
    /// that may be left out.
    static var parameterSummary: some ParameterSummary {
      Summary("Summarize \(\.$text)") {
        \.$about
      }
    }

    /// Summarize the text and hand the shortcut the Summary.
    ///
    /// - Throws: `SummaryFailure`, in the words Shortcuts shows, or `CancellationError` when
    ///   the shortcut itself is stopped, which is no failure to report.
    func perform() async throws -> some ReturnsValue<String> {
      let reporter = TranscriptionProgress(progress)
      let text = text
      let about = about

      // As for the other Action, only the handler below is told why the run ended.
      let cancellation = OSAllocatedUnfairLock<IntentCancellationReason?>(initialState: nil)

      do {
        let summary = try await performBackgroundTask {
          // There always is one in a build that offers the Action.
          guard let writer = await SharedLibrary.writer else { throw SummaryFailure.notWritten }
          // Making the download reads from disk whether the model is there. No screen has to
          // have started it for that.
          let action = await SummarizeTextAction(
            line: SharedLine.line, writer: writer, model: SharedSummaryModel.download)
          return try await action.summary(of: text, description: about) { reporter.record($0) }
        } onCancel: { reason in
          cancellation.withLock { $0 = reason }
        }
        return .result(value: summary)
      } catch {
        throw Self.failure(for: error, endedBy: cancellation.withLock { $0 })
      }
    }

    /// Say how the Action ends, by the rules of
    /// `TranscribeRecordingIntent.failure(for:endedBy:)`.
    static func failure(
      for error: any Error, endedBy reason: IntentCancellationReason?
    ) -> any Error {
      if let reason {
        return reason == .userCancelled ? CancellationError() : SummaryFailure.interrupted
      }
      if error is CancellationError || error is SummaryFailure { return error }
      return SummaryFailure.notWritten
    }
  }

  /// Say why there is no Summary in the words Shortcuts shows for it.
  extension SummaryFailure: @retroactive CustomLocalizedStringResourceConvertible {
    /// Return the failure's own sentence.
    public var localizedStringResource: LocalizedStringResource { "\(message)" }
  }
#endif
