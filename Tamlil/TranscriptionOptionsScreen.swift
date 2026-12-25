import SwiftUI
import TamlilCore

/// Let the person choose the options for a file they picked before its
/// Transcription starts, beginning with the ones they chose last.
struct TranscriptionOptionsScreen: View {
  /// The name of the file, as its Entry will show it.
  let name: String

  /// Called with the chosen options when the person starts the Transcription.
  let start: (TranscriptionOptions) -> Void

  /// Called when the person backs out.
  let cancel: () -> Void

  @State private var options = TranscriptionOptions.lastChosen

  var body: some View {
    NavigationStack {
      Form {
        Section("Recording") {
          Text(name)
        }
        Section("Options") {
          Toggle("Include Timestamps", isOn: $options.includesTimestamps)
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button("Transcribe") { start(options) }
          .buttonStyle(.borderedProminent)
          .frame(maxWidth: .infinity)
          .padding()
          .background(.bar)
      }
      .navigationTitle("Add File")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
      }
    }
  }
}
