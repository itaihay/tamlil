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
        Section {
          Text(name)
            .foregroundStyle(Theme.ink)
        } header: {
          Text("Recording")
            .foregroundStyle(Theme.ink2)
        }
        .sheetCells()
        Section {
          Toggle(isOn: $options.includesTimestamps) {
            Text("Include Timestamps")
              .foregroundStyle(Theme.ink)
          }
        } header: {
          Text("Options")
            .foregroundStyle(Theme.ink2)
        }
        .sheetCells()
      }
      .sheetBackground()
      .noticesAtTop(isOnRaised: true)
      .safeAreaInset(edge: .bottom) {
        Button("Transcribe") { start(options) }
          .buttonStyle(ProminentButtonStyle())
          .frame(maxWidth: .infinity)
          .padding(Theme.Distance.inset)
          .background(Theme.raised)
      }
      .navigationTitle("Add File")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
      }
    }
  }
}
