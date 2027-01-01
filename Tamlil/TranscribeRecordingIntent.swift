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

  /// Say what the Action does where Shortcuts lists it, and name its result
  /// so that a shortcut's later steps can speak of the Transcript.
  static let description = IntentDescription(
    "Turn a recording into Hebrew text on this phone.",
    categoryName: "Transcription",
    resultValueName: "Transcript")

  /// Run in the background, so that a shortcut gets its text without Tamlil
  /// coming to the foreground.
  static let supportedModes: IntentModes = .background

  /// Run in the app itself rather than in an extension, which is what lets
  /// this Action and the app's screens share one Line (see `SharedLine`).
  static let allowedExecutionTargets: IntentExecutionTargets = .main

  @Parameter(title: "Recording", supportedContentTypes: [.audio])
  var recording: IntentFile

  @Parameter(title: "Include Timestamps", default: true)
  var includeTimestamps: Bool

  /// Off in every shortcut that was made before it existed, and whatever the
  /// person chose in the app.
  @Parameter(title: "Detect Speakers", default: false)
  var detectSpeakers: Bool

  /// How many Speakers there are at most. It is empty, which is Automatic, in every shortcut that
  /// was made before it existed.
  ///
  /// It has no `inclusiveRange`, since a number outside it is no mistake while Speakers are not
  /// detected, and is otherwise refused in Tamlil's own words, also one from a variable.
  @Parameter(
    title: "Number of Speakers",
    description: "At most, from 2 to 10. Leave it empty for Automatic. Needs Detect Speakers.")
  var speakerLimit: Int?

  /// The Tags whose words help, of which a shortcut that was made before they existed has none.
  @Parameter(
    title: "Tags", description: "The words of these tags help to get names and terms right.")
  var tags: [TagEntity]?

  /// Read the Action as a sentence about its Recording, keeping the switches
  /// below it rather than in the sentence, where they would not read.
  static var parameterSummary: some ParameterSummary {
    Summary("Transcribe \(\.$recording)") {
      \.$includeTimestamps
      \.$detectSpeakers
      \.$speakerLimit
      \.$tags
    }
  }

  /// Transcribe the Recording and hand the shortcut its text.
  ///
  /// - Throws: `TranscriptionFailure.speakerLimitNotAllowed`, before anything is
  ///   started, when there can't be such a number of Speakers;
  ///   `TranscriptionFailure.interrupted` when the system ends the
  ///   run before the Transcription has finished, also when only the Speakers
  ///   were still to be detected;
  ///   `TranscriptionFailure.unreadableRecording` when the Recording's audio
  ///   cannot be read; `TranscriptionFailure.modelUnavailable` when the
  ///   speech model will not load; `CancellationError` when the shortcut
  ///   itself is stopped, which is no failure to report.
  func perform() async throws -> some ReturnsValue<String> {
    let reporter = TranscriptionProgress(progress)
    let file = recording
    let includingTimestamps = includeTimestamps
    let detectingSpeakers = detectSpeakers
    let speakerLimit = speakerLimit
    let tags = tags?.map(\.id) ?? []

    // The Action refuses it too, but only once the long-running task has begun.
    try TranscriptionOptions(detectsSpeakers: detectingSpeakers, speakerLimit: speakerLimit)
      .checkSpeakerLimit()

    // Why the run ended, which only the system knows. It says so through the
    // handler below and not through the error the work throws.
    let cancellation = OSAllocatedUnfairLock<IntentCancellationReason?>(initialState: nil)

    do {
      let text = try await performBackgroundTask {
        // The Line obtains the model, which reads tens of megabytes of weights
        // and on a cold launch from a shortcut is the longest stretch of the run
        // with nothing of its own to report. It belongs inside the long-running task rather
        // than in the few seconds allowed before one starts.
        let action = await TranscribeRecordingAction(line: SharedLine.line)
        let words = await Self.words(of: tags)
        return try await file.withFile(contentType: .audio, allowOpenInPlace: true) {
          url, openedInPlace in
          // A Recording opened where it lies belongs to the shortcut and not
          // to the app, so it may be read only between these two calls.
          let isScoped = openedInPlace && url.startAccessingSecurityScopedResource()
          defer {
            if isScoped { url.stopAccessingSecurityScopedResource() }
          }
          return try await action.text(
            of: url, includingTimestamps: includingTimestamps,
            detectingSpeakers: detectingSpeakers, speakerLimit: speakerLimit,
            helpedBy: words
          ) {
            reporter.record($0)
          }
        }
      } onCancel: { reason in
        cancellation.withLock { $0 = reason }
      }
      return .result(value: text)
    } catch {
      throw Self.failure(for: error, endedBy: cancellation.withLock { $0 })
    }
  }

  /// Return the words of the Tags that a shortcut chose, as they are now. The Library is left alone
  /// if it chose none, as it may never have been opened in this process.
  @MainActor
  private static func words(of tags: [UUID]) -> [String] {
    guard !tags.isEmpty else { return [] }
    let library = SharedLibrary.library
    return tags.compactMap { library.tag(withLastingID: $0) }
      .flatMap { library.helpfulWords(of: $0.id) }
  }

  /// Say how the Action ends, given the `error` its work threw and the
  /// `reason` the system gave for ending the run, if it ended it at all.
  ///
  /// The reason is read before the error because a run the system withdrew
  /// surfaces as whatever the framework happened to throw, which on its own
  /// cannot be told from a Recording that could not be read. A reason that
  /// has yet to be recorded is no reason at all: the handler that records it
  /// is not promised to have run by the time the work throws, and inventing
  /// an interruption from its silence would report one for every shortcut
  /// the person stops.
  static func failure(
    for error: any Error, endedBy reason: IntentCancellationReason?
  ) -> any Error {
    if let reason {
      // Stopping the shortcut is the person's own doing and wants nothing
      // said of it; a run the system ended for reasons of its own leaves a
      // Recording still untranscribed, which does.
      if reason == .userCancelled { return CancellationError() }
      return TranscriptionFailure.interrupted
    }
    if error is CancellationError { return error }
    if let failure = error as? TranscriptionFailure { return failure }
    // All that is left to fail is reaching the Recording's audio: the
    // shortcut passed something this app cannot read as a Recording.
    return TranscriptionFailure.unreadableRecording
  }
}

/// Say a failed Transcription in the words Shortcuts shows for it.
///
/// The conformance is retroactive because the failure is Tamlil's own type
/// and the protocol Apple's, and the two can only meet here: `TamlilCore`
/// holds the words but must not depend on App Intents.
extension TranscriptionFailure: @retroactive CustomLocalizedStringResourceConvertible {
  /// Return the failure's own sentence, which is what Shortcuts shows.
  public var localizedStringResource: LocalizedStringResource { "\(message)" }
}
