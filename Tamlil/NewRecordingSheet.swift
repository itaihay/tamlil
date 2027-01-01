import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the file a person picked and let them choose the options for its Transcription
/// before that starts, beginning with the ones they chose last, and its Tags. If the file
/// is that of an Unsaved Recording with a Transcript, there is only that to save. If the
/// Library has the file already, lead to its Entry instead.
struct NewRecordingSheet: View {
  let library: Library<SpeechModel>
  let picked: PickedRecording

  /// What the Library found out about the file.
  let file: ExaminedFile

  /// Called with the chosen options and Tags when the person starts the Transcription, or saves
  /// the Transcript there is.
  let start: (TranscriptionOptions, Set<Tag.ID>) -> Void

  /// Called when the person asks to see the Entry that already holds the file.
  let jump: (Entry.ID) -> Void

  /// Called when the person backs out.
  let cancel: () -> Void

  @State private var options = TranscriptionOptions.lastChosen

  /// The Tags it gets, which are none until the person picks some.
  @State private var tags: Set<Tag.ID> = []

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    OptionsSheet(
      title: file.existing == nil ? "New Recording" : "Already Saved", cancelTitle: "Cancel",
      cancel: cancel, mainTitle: mainTitle, main: goOn,
      // It has a row more than the others, and is to show where the Recording goes.
      detent: .fraction(0.76)
    ) {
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
          OptionRows(
            library: library, options: $options, tags: $tags,
            hasTranscript: library.hasTranscript(of: file))
          placeRow
        } footer: {
          Text(keepingText(ahead: library.aheadCount(of: file)))
            .foregroundStyle(Theme.ink2)
        }
        .sheetCells()
      }
    }
  }

  /// Show the name of the file as Files has it, with its length and size.
  private var fileRow: some View {
    SheetRecordingRow(name: picked.file.lastPathComponent, details: file.detailsText)
  }

  private var placeRow: some View {
    let layout = typeSize.sideBySide(spacing: Theme.Distance.besideText)
    return layout {
      SettingLabel(title: "Saved in", symbol: "folder")
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(library.title(of: picked.place))
        .foregroundStyle(Theme.ink2)
    }
    .font(Theme.Style.body)
    .accessibilityElement(children: .combine)
  }

  private var mainTitle: String {
    if file.existing != nil { return "Jump to Entry" }
    // It may be finished while the sheet is open.
    return library.hasTranscript(of: file) ? "Save" : "Transcribe"
  }

  /// Do what the main button says.
  private func goOn() {
    if let existing = file.existing {
      jump(existing.id)
    } else {
      start(options, tags)
    }
  }
}
