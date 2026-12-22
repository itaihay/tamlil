import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit
import UniformTypeIdentifiers

/// Let a person choose a Recording from Files, follow and cancel its
/// Transcription, and read, copy or share its Transcript.
struct RecordingScreen: View {
  /// Where the screen stands with the Recording that was last chosen.
  private enum Stage: Equatable {
    case waiting
    /// A Transcription was requested, and this fraction of the Recording
    /// has been processed.
    case transcribing(Double)
    case finished(Transcript)
    case failed
  }

  let transcriber: Transcriber<SpeechModel>

  @State private var stage = Stage.waiting
  @State private var isChoosing = false

  /// The task behind the Transcription on screen, kept so Cancel can reach it.
  @State private var transcription: Task<Void, Never>?

  var body: some View {
    VStack(spacing: 16) {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      if case .transcribing = stage {
        Button("Cancel", role: .cancel) { cancel() }
          .buttonStyle(.bordered)
      } else {
        Button("Choose Recording") { isChoosing = true }
          .buttonStyle(.borderedProminent)
      }
    }
    .padding()
    .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.mpeg4Audio, .mp3, .wav]) {
      result in
      guard case .success(let recording) = result else { return }
      transcription?.cancel()
      transcription = Task { await transcribe(recording) }
    }
  }

  @ViewBuilder private var content: some View {
    switch stage {
    case .waiting:
      Text(ModelStatus.loaded.message)
    case .transcribing(let fraction):
      ProgressView("Transcribing…", value: fraction)
    case .finished(let transcript) where transcript.segments.isEmpty:
      Text("No speech found.")
    case .finished(let transcript):
      finished(transcript)
    case .failed:
      Text(TranscriptionFailure.unreadableRecording.message)
    }
  }

  /// Show a finished Transcript, with the two ways of taking it out of the app.
  ///
  /// Copy and Share are handed the very string that is on screen, so that
  /// what a person reads and what they pass on cannot drift apart.
  @ViewBuilder private func finished(_ transcript: Transcript) -> some View {
    let shown = transcript.text(includingTimestamps: true)

    VStack(spacing: 16) {
      ScrollView {
        Text(shown)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      // The text is Hebrew, so it starts at the right edge whatever the
      // language of the interface around it.
      .environment(\.layoutDirection, .rightToLeft)

      HStack(spacing: 24) {
        Button("Copy", systemImage: "document.on.document") {
          UIPasteboard.general.string = shown
        }
        ShareLink(item: shown)
      }
      .buttonStyle(.bordered)
    }
  }

  /// Give up the Transcription on screen and return to waiting at once,
  /// without waiting for the Block in hand to be recognized.
  private func cancel() {
    transcription?.cancel()
    transcription = nil
    stage = .waiting
  }

  /// Run one Transcription of `recording`, showing its progress as it goes
  /// and its Transcript once it has finished.
  ///
  /// Once its task is cancelled the screen belongs to whatever came next,
  /// so from then on this leaves the stage alone.
  private func transcribe(_ recording: URL) async {
    stage = .transcribing(0)

    // A Recording picked from Files lives outside the app's sandbox and
    // can be read only between these two calls.
    let isScoped = recording.startAccessingSecurityScopedResource()
    defer {
      if isScoped { recording.stopAccessingSecurityScopedResource() }
    }

    // Only the latest fraction is worth showing, so a screen that falls
    // behind the recognizer skips ahead instead of queueing updates.
    let (fractions, reports) = AsyncStream.makeStream(
      of: Double.self, bufferingPolicy: .bufferingNewest(1))
    async let outcome = transcript(of: recording, by: transcriber, reportingTo: reports)
    for await fraction in fractions where !Task.isCancelled {
      stage = .transcribing(fraction)
    }

    let transcript = await outcome
    guard !Task.isCancelled else { return }
    stage = transcript.map(Stage.finished) ?? .failed
  }
}

/// Return the Transcript of `recording`, or `nil` if its Transcription failed or
/// was cancelled.
///
/// Each fraction of the Recording processed goes to `reports`, which is
/// finished when the Transcription ends, however it ends.
private func transcript(
  of recording: URL, by transcriber: Transcriber<SpeechModel>,
  reportingTo reports: AsyncStream<Double>.Continuation
) async -> Transcript? {
  defer { reports.finish() }
  return try? await transcriber.transcribe(recording) { reports.yield($0) }
}
