// The Action is in no other build yet.
#if DEBUG
  import AppIntents
  import Foundation
  import TamlilCore
  import Testing

  @testable import Tamlil

  /// Specify how the **Summarize Text** Action presents itself to Shortcuts. What it does is
  /// specified in `TamlilCore`.
  @Suite struct SummarizeTextIntentTests {
    /// Guard the name a shortcut finds the Action under.
    @Test func isOfferedToShortcutsAsSummarizeText() {
      #expect(String(localized: SummarizeTextIntent.title) == "Summarize Text")
    }

    /// Guard that it runs without Tamlil opening, in the app's own process, where the one
    /// Line is.
    @Test func runsInTheBackgroundInTheAppsOwnProcess() {
      #expect(SummarizeTextIntent.supportedModes == .background)
      #expect(!SummarizeTextIntent.openAppWhenRun)
      #expect(SummarizeTextIntent.allowedExecutionTargets == .main)
    }

    /// Guard that a failed Action says why in the words the app has for it.
    @Test(arguments: SummaryFailure.allCases)
    func tellsShortcutsWhyItFailed(_ failure: SummaryFailure) {
      #expect(String(localized: failure.localizedStringResource) == failure.message)
      let ending = SummarizeTextIntent.failure(for: failure, endedBy: nil)
      #expect(ending as? SummaryFailure == failure)
    }

    /// Guard the difference between a run the system ended, which is told, and a shortcut the
    /// person stopped, which is not.
    @Test func tellsAnInterruptionFromAStoppedShortcut() {
      let error = CancellationError()

      #expect(
        SummarizeTextIntent.failure(for: error, endedBy: .timeout) as? SummaryFailure
          == .interrupted)
      #expect(
        SummarizeTextIntent.failure(for: error, endedBy: .userCancelled) is CancellationError)
      #expect(SummarizeTextIntent.failure(for: error, endedBy: nil) is CancellationError)
    }
  }
#endif
