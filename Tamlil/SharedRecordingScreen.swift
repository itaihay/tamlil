import SwiftUI
import TamlilCore

/// Transcribe one Recording shared from another app, which starts as soon as
/// this screen appears, and show its Transcript without saving it (ADR 0003).
struct SharedRecordingScreen: View {
  /// Where the screen stands with the Recording.
  private enum Stage {
    /// This fraction of the Recording has been processed.
    case transcribing(Double)
    case finished(Transcript)
    case failed(TranscriptionFailure)
  }

  let recording: URL
  let sharedRecordings: SharedRecordings

  /// Set to false once the Transcription has ended, however it ended.
  @Binding var isTranscribing: Bool

  /// Called when the person cancels, or has finished with the Transcript.
  let close: () -> Void

  @State private var stage = Stage.transcribing(0)

  var body: some View {
    NavigationStack {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .navigationTitle(recording.deletingPathExtension().lastPathComponent)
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
    case .transcribing(let fraction):
      VStack(spacing: 16) {
        ProgressView("Transcribing…", value: fraction)
        Button("Cancel", role: .cancel, action: close)
          .buttonStyle(.bordered)
      }
    case .finished(let transcript):
      TranscriptView(transcript: transcript)
    case .failed(let failure):
      Text(failure.message)
        .multilineTextAlignment(.center)
    }
  }

  /// Run the Transcription, showing its progress as it goes and its
  /// Transcript once it has finished.
  ///
  /// Once its task is cancelled the main screen belongs to whatever came
  /// next, so from then on this leaves `isTranscribing` alone.
  private func transcribe() async {
    // A shared Recording is a copy that only this Transcription reads.
    defer { sharedRecordings.discard(recording) }

    // Only the latest fraction is worth showing, so a screen that falls
    // behind the recognizer skips ahead instead of queueing updates.
    let (fractions, reports) = AsyncStream.makeStream(
      of: Double.self, bufferingPolicy: .bufferingNewest(1))
    async let outcome = transcript(of: recording, reportingTo: reports)
    for await fraction in fractions where !Task.isCancelled {
      stage = .transcribing(fraction)
    }

    let result = await outcome
    guard !Task.isCancelled else { return }
    switch result {
    case .success(let transcript): stage = .finished(transcript)
    case .failure(let failure): stage = .failed(failure)
    }
    isTranscribing = false
  }
}

/// Return the Transcript of `recording`, or why there is none, waiting for
/// the speech model first if it is still loading.
///
/// Each fraction of the Recording processed goes to `reports`, which is
/// finished when the Transcription ends, however it ends.
private func transcript(
  of recording: URL, reportingTo reports: AsyncStream<Double>.Continuation
) async -> Result<Transcript, TranscriptionFailure> {
  defer { reports.finish() }
  do {
    let transcriber = try await SharedTranscriber.transcriber()
    return .success(try await transcriber.transcribe(recording) { reports.yield($0) })
  } catch let failure as TranscriptionFailure {
    return .failure(failure)
  } catch {
    return .failure(.unreadableRecording)
  }
}
