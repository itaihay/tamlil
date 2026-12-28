import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the file a person picked and let them choose the options for its Transcription
/// before that starts, beginning with the ones they chose last. If the file is that of an
/// Unsaved Recording with a Transcript, there is only that to save. If the Library has the
/// file already, lead to its Entry instead.
struct NewRecordingSheet: View {
  let library: Library<SpeechModel>
  let picked: PickedRecording

  /// What the Library found out about the file.
  let file: ExaminedFile

  /// Called with the chosen options when the person starts the Transcription, or saves the
  /// Transcript there is.
  let start: (TranscriptionOptions) -> Void

  /// Called when the person asks to see the Entry that already holds the file.
  let jump: (Entry.ID) -> Void

  /// Called when the person backs out.
  let cancel: () -> Void

  @State private var options = TranscriptionOptions.lastChosen

  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .body) private var iconColumn = Theme.Distance.iconColumn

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
            optionRow("Timestamps", symbol: "clock", isOn: $options.includesTimestamps)
            // Nothing more is done to a Recording that has its Transcript.
            if !library.hasTranscript(of: file) {
              optionRow("Detect Speakers", symbol: "person.2", isOn: $options.detectsSpeakers)
            }
            placeRow
          } footer: {
            Text(keepingText(ahead: library.aheadCount(of: file)))
              .foregroundStyle(Theme.ink2)
          }
          .sheetCells()
        }
      }
      // Less than the system's, for half a screen to show all there is to say.
      .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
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
    .labelStyle(RowLabelStyle())
    .accessibilityElement(children: .combine)
  }

  private func optionRow(_ title: String, symbol: String, isOn: Binding<Bool>) -> some View {
    let label = settingLabel(title, symbol: symbol)
    return Group {
      if typeSize.isAccessibilitySize {
        // The switch goes below, since beside it the word would be broken in two.
        VStack(alignment: .leading, spacing: Theme.Distance.close) {
          label
            .accessibilityHidden(true)
          Toggle(title, isOn: isOn)
            .labelsHidden()
        }
      } else {
        Toggle(isOn: isOn) { label }
      }
    }
    .tint(Theme.blueFill)
  }

  private var placeRow: some View {
    let layout = typeSize.sideBySide(spacing: Theme.Distance.besideText)
    return layout {
      settingLabel("Saved in", symbol: "folder")
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(library.title(of: picked.place))
        .foregroundStyle(Theme.ink2)
    }
    .font(Theme.Style.body)
    .accessibilityElement(children: .combine)
  }

  private func settingLabel(_ title: String, symbol: String) -> some View {
    Label {
      Text(title)
        .foregroundStyle(Theme.ink)
    } icon: {
      icon(symbol)
    }
    .labelStyle(RowLabelStyle())
  }

  /// Not blue, since a tap on it does nothing. A symbol wider than the column reaches out of it on
  /// both sides, for the words of all rows to begin at one line.
  private func icon(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .foregroundStyle(Theme.ink2)
      .frame(width: typeSize.isAccessibilitySize ? nil : iconColumn)
      .accessibilityHidden(true)
  }

  @ViewBuilder private var mainButton: some View {
    if let existing = file.existing {
      WideButton(title: "Jump to Entry") { jump(existing.id) }
    } else {
      // It may be finished while the sheet is open.
      WideButton(title: library.hasTranscript(of: file) ? "Save" : "Transcribe") {
        start(options)
      }
    }
  }
}
