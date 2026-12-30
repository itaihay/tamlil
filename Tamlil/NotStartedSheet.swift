import SwiftUI
import TamlilCore
import TamlilEngine

/// Ask for the options and the Tags of a Recording that is not started, whether it was just shared,
/// waits to be saved or has an Entry. It has what the `NewRecordingSheet` has. Closing it leaves
/// the Recording as it is.
struct NotStartedSheet: View {
  let library: Library<SpeechModel>

  /// The Recording as it was when this opened.
  let recording: any KeptRecording

  /// Whether it has an Entry.
  let isSaved: Bool

  /// Called with the chosen options, and all the Tags the Recording is to have, when the person
  /// starts the Transcription.
  let start: (TranscriptionOptions, Set<Tag.ID>) -> Void

  /// Called when the person backs out.
  let close: () -> Void

  @State private var options = TranscriptionOptions.lastChosen

  /// Those it gets, beginning with the ones that were put on it in the list or on its page.
  @State private var tags: Set<Tag.ID>

  init(
    library: Library<SpeechModel>, recording: any KeptRecording, isSaved: Bool,
    start: @escaping (TranscriptionOptions, Set<Tag.ID>) -> Void, close: @escaping () -> Void
  ) {
    self.library = library
    self.recording = recording
    self.isSaved = isSaved
    self.start = start
    self.close = close
    _tags = State(initialValue: Set(recording.tags.map(\.id)))
  }

  var body: some View {
    OptionsSheet(
      title: "Transcription Options", cancelTitle: "Close", cancel: close,
      mainTitle: "Transcribe", main: { start(options, tags) }
    ) {
      Section {
        SheetRecordingRow(name: recording.name, details: recording.addedText(now: .now))
      }
      .sheetCells()
      Section {
        OptionRows(library: library, options: $options, tags: $tags)
      } footer: {
        Text(footer)
          .foregroundStyle(Theme.ink2)
      }
      .sheetCells()
    }
  }

  /// Say where the Recording is if this is closed, and how many are ahead of it, if any are.
  private var footer: String {
    let place =
      isSaved
      ? "Until you start it, it stays in the Library."
      : "Until you start it, it stays under Not Saved."
    return [place, aheadText(library.aheadCount)].compactMap(\.self).joined(separator: " ")
  }
}
