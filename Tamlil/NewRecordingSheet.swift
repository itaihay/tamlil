import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the file a person picked and let them choose the options for its Transcription
/// before that starts, beginning with the ones they chose last. If the Library has the
/// file already, lead to its Entry instead.
struct NewRecordingSheet: View {
  let library: Library<SpeechModel>
  let picked: PickedRecording

  /// What the Library found out about the file.
  let file: ExaminedFile

  /// Called with the chosen options when the person starts the Transcription.
  let start: (TranscriptionOptions) -> Void

  /// Called when the person asks to see the Entry that already holds the file.
  let jump: (Entry.ID) -> Void

  /// Called when the person backs out.
  let cancel: () -> Void

  @State private var options = TranscriptionOptions.lastChosen

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NavigationStack {
      Form {
        if let existing = file.existing {
          Section {
            fileRow
          } footer: {
            Text(alreadySavedText(picked.name, as: existing.name))
              .foregroundStyle(Theme.ink2)
          }
          .sheetCells()
        } else {
          Section { fileRow }
            .sheetCells()
          Section {
            timestampsRow
            placeRow
          } footer: {
            Text(keepingText(ahead: library.underwayCount))
              .foregroundStyle(Theme.ink2)
          }
          .sheetCells()
        }
      }
      .sheetBackground()
      .noticesAtTop(isOnRaised: true)
      .safeAreaInset(edge: .bottom) {
        mainButton
          .padding(Theme.Distance.inset)
          .background(Theme.raised)
      }
      .navigationTitle(file.existing == nil ? "New Recording" : "Already Saved")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
      }
    }
    // Half a screen has no room for very large text between the bar and the button.
    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
  }

  /// Show the name of the file as Files has it, with its length and size.
  private var fileRow: some View {
    Label {
      VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
        Text(picked.file.lastPathComponent)
          .font(Theme.Style.entryName)
          .foregroundStyle(Theme.ink)
        if !file.detailsText.isEmpty {
          Text(file.detailsText)
            .font(Theme.Style.small)
            .foregroundStyle(Theme.ink2)
        }
      }
      .multilineTextAlignment(.leading)
    } icon: {
      icon("waveform")
    }
    .accessibilityElement(children: .combine)
  }

  private var timestampsRow: some View {
    Toggle(isOn: $options.includesTimestamps) {
      Label {
        Text("Timestamps")
          .foregroundStyle(Theme.ink)
      } icon: {
        icon("clock")
      }
    }
    .tint(Theme.blueFill)
  }

  private var placeRow: some View {
    LabeledContent {
      Text(library.title(of: picked.place))
        .foregroundStyle(Theme.ink2)
    } label: {
      Label {
        Text("Saved in")
          .foregroundStyle(Theme.ink)
      } icon: {
        icon("folder")
      }
    }
  }

  /// Not blue, since a tap on it does nothing.
  private func icon(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .foregroundStyle(Theme.ink2)
      .accessibilityHidden(true)
  }

  @ViewBuilder private var mainButton: some View {
    if let existing = file.existing {
      WideButton(title: "Jump to Entry") { jump(existing.id) }
    } else {
      WideButton(title: "Transcribe") { start(options) }
    }
  }
}
