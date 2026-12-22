import AppIntents
import Foundation
import TamlilCore
import TamlilEngine
import UniformTypeIdentifiers
import os

/// Offer Shortcuts the **Transcribe Recording** Action: a shortcut hands it
/// one Recording and receives the Transcript as text.
///
/// The Transcription runs inside `performBackgroundTask`, iOS 27's
/// long-running mode, so that it is not cut off after the seconds an
/// ordinary background Action is allowed, however long the Recording is
/// (ADR 0001). The price of that mode is reporting progress throughout,
/// which `TranscriptionProgress` does: the system withdraws a long-running
/// intent that goes quiet.
///
/// Everything the Action does once it holds the audio belongs to
/// `TranscribeRecordingAction`, which is specified without an intent
/// runtime; what is left here is the intent's own vocabulary.
struct TranscribeRecordingIntent: AppIntent, LongRunningIntent, CancellableIntent {
  static let title: LocalizedStringResource = "Transcribe Recording"

  static let description = IntentDescription(
    "Turn a recording into Hebrew text on this phone.",
    categoryName: "Transcription",
    resultValueName: "Transcript")

  /// Run in the background, so that a shortcut gets its text without Tamlil
  /// coming to the foreground.
  static let supportedModes: IntentModes = .background

  /// Run in the app itself rather than in an extension, which is what lets
  /// this Action and the app's screen share one transcriber, and so one
  /// queue (see `SharedTranscriber`).
  static let allowedExecutionTargets: IntentExecutionTargets = .main

  @Parameter(title: "Recording", supportedContentTypes: [.audio])
  var recording: IntentFile

  @Parameter(title: "Include Timestamps", default: true)
  var includeTimestamps: Bool

  static var parameterSummary: some ParameterSummary {
    Summary("Transcribe \(\.$recording)") {
      \.$includeTimestamps
    }
  }

  /// Transcribe the Recording and hand the shortcut its text.
  ///
  /// - Throws: `TranscriptionFailure.interrupted` when the system ends the
  ///   run before the Transcription has finished;
  ///   `TranscriptionFailure.unreadableRecording` when the Recording's audio
  ///   cannot be read; `TranscriptionFailure.modelUnavailable` when the
  ///   speech model will not load; `CancellationError` when the shortcut
  ///   itself is stopped, which is no failure to report.
  func perform() async throws -> some ReturnsValue<String> {
    let action = TranscribeRecordingAction(transcriber: try await SharedTranscriber.transcriber())
    let reporter = TranscriptionProgress(progress)
    let file = recording
    let includingTimestamps = includeTimestamps

    // Why the run ended, as only the system can say. It is written once, by
    // the handler below, and read once the operation has thrown.
    let cancellation = OSAllocatedUnfairLock<IntentCancellationReason?>(initialState: nil)

    do {
      let text = try await performBackgroundTask {
        try await file.withFile(contentType: .audio, allowOpenInPlace: true) { url, openedInPlace in
          try await Self.text(
            of: url, openedInPlace: openedInPlace, by: action,
            includingTimestamps: includingTimestamps, reportingTo: reporter)
        }
      } onCancel: { reason in
        cancellation.withLock { $0 = reason }
      }
      return .result(value: text)
    } catch is CancellationError {
      // A shortcut the person stopped wants nothing said about it; a run the
      // system ended leaves a Recording still untranscribed, which does.
      guard cancellation.withLock({ $0 }) == .userCancelled else {
        throw TranscriptionFailure.interrupted
      }
      throw CancellationError()
    } catch let failure as TranscriptionFailure {
      throw failure
    } catch {
      // All that is left to fail is reaching the Recording's audio: the
      // shortcut passed something this app cannot read as a Recording.
      throw TranscriptionFailure.unreadableRecording
    }
  }

  /// Transcribe the audio at `url` and return the text the shortcut receives.
  ///
  /// A Recording opened where it lies belongs to the shortcut and not to the
  /// app, so it may be read only between the two security-scope calls.
  private static func text(
    of url: URL, openedInPlace: Bool, by action: TranscribeRecordingAction<SpeechModel>,
    includingTimestamps: Bool, reportingTo reporter: TranscriptionProgress
  ) async throws -> String {
    let isScoped = openedInPlace && url.startAccessingSecurityScopedResource()
    defer {
      if isScoped { url.stopAccessingSecurityScopedResource() }
    }
    return try await action.text(of: url, includingTimestamps: includingTimestamps) {
      reporter.record($0)
    }
  }
}

/// Say a failed Transcription in the words Shortcuts shows for it.
///
/// The conformance is retroactive because the failure is Tamlil's own type
/// and the protocol Apple's, and the two can only meet here: `TamlilCore`
/// holds the words but must not depend on App Intents.
extension TranscriptionFailure: @retroactive CustomLocalizedStringResourceConvertible {
  public var localizedStringResource: LocalizedStringResource { "\(message)" }
}
