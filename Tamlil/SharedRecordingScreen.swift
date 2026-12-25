import SwiftUI
import TamlilCore

/// Transcribe one Recording shared from another app, which starts as soon as
/// this screen appears with the options chosen last, and show its Transcript
/// without saving it (ADR 0003).
struct SharedRecordingScreen: View {
  /// Where the screen stands with the Recording.
  private enum Stage {
    /// The Transcription has got this far.
    case transcribing(TranscriptionUpdate)
    case finished(Transcript)
    case failed(TranscriptionFailure)
  }

  let recording: URL
  let sharedRecordings: SharedRecordings

  /// Set to false once the Transcription has ended, however it ended.
  @Binding var isTranscribing: Bool

  /// Called when the person cancels, or has finished with the Transcript.
  let close: () -> Void

  @State private var stage = Stage.transcribing(
    TranscriptionUpdate(fraction: 0, text: LiveText()))

  /// Taken from the last choice when the screen appears, and from then on this
  /// Recording's own.
  @State private var options = TranscriptionOptions.lastChosen

  var body: some View {
    NavigationStack {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .navigationTitle(Entry.firstName(for: recording))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          if !isTranscribing {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
          }
        }
    }
    // Closing the screen takes this task with it, which is what cancels.
    .task { await transcribe() }
  }

  @ViewBuilder private var content: some View {
    switch stage {
    case .transcribing(let update):
      VStack(spacing: 16) {
        ProgressView("Transcribing…", value: update.fraction)
        LiveTextView(text: update.text, includesTimestamps: options.includesTimestamps)
        Button("Cancel", role: .cancel, action: close)
          .buttonStyle(.bordered)
      }
    case .finished(let transcript):
      TranscriptView(
        transcript: transcript, includesTimestamps: options.includesTimestamps
      ) {
        options.includesTimestamps = $0
      }
    case .failed(let failure):
      Text(failure.message)
        .multilineTextAlignment(.center)
    }
  }

  /// Run the Transcription, in the background too if the person leaves the app,
  /// showing its progress and the text recognized so far as it goes, and its
  /// Transcript once it has finished.
  ///
  /// Once its task is cancelled the main screen belongs to whatever came
  /// next, so from then on this leaves `isTranscribing` alone.
  private func transcribe() async {
    // A shared Recording is a copy that only this Transcription reads.
    defer { sharedRecordings.discard(recording) }

    // Each update holds everything the ones before it did, so a screen that
    // falls behind the recognizer skips to the latest instead of queueing
    // them, and the recognizer never waits for the screen.
    let (updates, reports) = AsyncStream.makeStream(
      of: TranscriptionUpdate.self, bufferingPolicy: .bufferingNewest(1))
    let transcription = Task { await transcript(of: recording, reportingTo: reports) }
    let member = SharedTranscriber.continued.add { member in
      member.end(finished: false)
      transcription.cancel()
      stage = .failed(.interrupted)
      isTranscribing = false
    }
    defer { member.end(finished: false) }
    for await update in updates where !Task.isCancelled && !transcription.isCancelled {
      stage = .transcribing(update)
      member.report(update.fraction)
    }
    if Task.isCancelled {
      // At once, and not when the Block in hand has been recognized.
      member.end(finished: false)
      transcription.cancel()
    }

    let result = await transcription.value
    guard !Task.isCancelled, !transcription.isCancelled else { return }
    isTranscribing = false
    switch result {
    case .success(let transcript):
      stage = .finished(transcript)
      member.end(finished: true)
    case .failure(let failure):
      stage = .failed(failure)
    }
  }
}

/// Return the Transcript of `recording`, or why there is none, waiting for
/// the speech model first if it is still loading.
///
/// How far it has got after each Block goes to `reports`, which is finished
/// when the Transcription ends, however it ends.
private func transcript(
  of recording: URL, reportingTo reports: AsyncStream<TranscriptionUpdate>.Continuation
) async -> Result<Transcript, TranscriptionFailure> {
  defer { reports.finish() }
  do {
    let transcriber = try await SharedTranscriber.transcriber()
    return .success(try await transcriber.transcribe(recording, following: { reports.yield($0) }))
  } catch let failure as TranscriptionFailure {
    return .failure(failure)
  } catch {
    return .failure(.unreadableRecording)
  }
}
