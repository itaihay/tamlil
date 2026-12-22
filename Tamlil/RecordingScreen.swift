import SwiftUI
import TamlilCore
import TamlilEngine
import UniformTypeIdentifiers

/// Let a person choose a Recording from Files and read its text.
struct RecordingScreen: View {
  /// Where the screen stands with the Recording that was last chosen.
  private enum Stage: Equatable {
    case waiting
    case transcribing
    case finished(String)
    case failed
  }

  let model: SpeechModel

  @State private var stage = Stage.waiting
  @State private var isChoosing = false

  var body: some View {
    VStack(spacing: 16) {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      Button("Choose Recording") { isChoosing = true }
        .buttonStyle(.borderedProminent)
        .disabled(stage == .transcribing)
    }
    .padding()
    .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.mpeg4Audio, .mp3, .wav]) {
      result in
      guard case .success(let recording) = result else { return }
      Task { await transcribe(recording) }
    }
  }

  @ViewBuilder private var content: some View {
    switch stage {
    case .waiting:
      Text(ModelStatus.loaded.message)
    case .transcribing:
      ProgressView("Transcribing…")
    case .finished(let text):
      ScrollView {
        Text(text)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      // The text is Hebrew, so it starts at the right edge whatever the
      // language of the interface around it.
      .environment(\.layoutDirection, .rightToLeft)
    case .failed:
      Text("This recording's format isn't supported.")
    }
  }

  /// Run one Transcription of `recording` away from the main actor, and
  /// show its text once it has finished.
  private func transcribe(_ recording: URL) async {
    stage = .transcribing
    let model = model
    let text = await Task.detached(priority: .userInitiated) { () -> String? in
      // A Recording picked from Files lives outside the app's sandbox and
      // can be read only between these two calls.
      let isScoped = recording.startAccessingSecurityScopedResource()
      defer {
        if isScoped { recording.stopAccessingSecurityScopedResource() }
      }
      return try? Transcriber(recognizer: model).transcribe(recording)
    }.value
    stage = text.map(Stage.finished) ?? .failed
  }
}
