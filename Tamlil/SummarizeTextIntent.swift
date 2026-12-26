import AppIntents
import TamlilCore
import TamlilEngine
import os

/// Offer Shortcuts the **Summarize Text** Action: a shortcut hands it any text, such as what
/// **Transcribe Recording** returned, and receives its Summary as text.
///
/// It runs as long as it takes, as `TranscribeRecordingIntent` does and by the same means.
/// What it does is in `SummarizeTextAction`.
struct SummarizeTextIntent: AppIntent, LongRunningIntent, CancellableIntent {
  static let title: LocalizedStringResource = "Summarize Text"

  static let description = IntentDescription(
    "Write a short Hebrew summary of a text on this phone.",
    categoryName: "Summaries",
    resultValueName: "Summary")

  static let supportedModes: IntentModes = .background

  // In the app itself, for the reason `TranscribeRecordingIntent` gives.
  static let allowedExecutionTargets: IntentExecutionTargets = .main

  @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
  var text: String

  @Parameter(
    title: "What It Is",
    description: "For example, a budget meeting with Dana. It helps to get names and terms right.")
  var about: String?

  static var parameterSummary: some ParameterSummary {
    Summary("Summarize \(\.$text)") {
      \.$about
    }
  }

  /// Summarize the text and hand the shortcut the Summary.
  ///
  /// - Throws: `SummaryFailure`, in the words Shortcuts shows, or `CancellationError` when
  ///   the shortcut itself is stopped.
  func perform() async throws -> some ReturnsValue<String> {
    let reporter = TranscriptionProgress(progress)
    let (text, about) = (text, about)
    // As for the other Action, only the handler below is told why the run ended.
    let cancellation = OSAllocatedUnfairLock<IntentCancellationReason?>(initialState: nil)
    do {
      let summary = try await performBackgroundTask {
        let action = await SummarizeTextAction(line: SharedLine.line) {
          SharedSummaryModel.writer
        }
        return try await action.summary(of: text, description: about) { reporter.record($0) }
      } onCancel: { reason in
        cancellation.withLock { $0 = reason }
      }
      return .result(value: summary)
    } catch {
      throw Self.failure(for: error, endedBy: cancellation.withLock { $0 })
    }
  }

  /// Say how the Action ends, as `TranscribeRecordingIntent.failure(for:endedBy:)` does.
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
  public var localizedStringResource: LocalizedStringResource { "\(message)" }
}
