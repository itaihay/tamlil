import SwiftUI
import TamlilCore
import TamlilEngine

/// Show one Entry: the player of its Recording, and below it its Transcript, or
/// where its Transcription stands, with the text recognized so far, and what can be
/// done about it.
struct EntryScreen: View {
  let library: Library<SpeechModel>
  let player: Player
  let id: Entry.ID

  /// The words to search its Transcript for from the start, if the person came
  /// from a search that found them there.
  let openingWords: String?

  /// Called when the person asks to rename the Entry.
  let onRename: (Entry) -> Void

  /// Called when the person asks to put Tags on the Entry or take them off.
  let onTag: () -> Void

  var body: some View {
    if let entry = library.entries.first(where: { $0.id == id }),
      let audio = library.audio(of: id)
    {
      VStack(spacing: 16) {
        tagsButton(for: entry)
        PlayerView(player: player, recording: .entry(id), file: audio)
        content(of: entry, audio: audio)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .padding()
      .navigationTitle(entry.name)
      .navigationBarTitleDisplayMode(.inline)
      // What tapping the name opens.
      .toolbarTitleMenu {
        Button("Rename", systemImage: "pencil") { onRename(entry) }
        Button("Tags", systemImage: "tag", action: onTag)
      }
    }
  }

  @ViewBuilder private func content(of entry: Entry, audio: URL) -> some View {
    switch entry.state {
    case .waiting:
      VStack(spacing: 16) {
        Text("Waiting to be transcribed.")
        cancelButton
      }
    case .transcribing:
      VStack(spacing: 16) {
        ProgressView("Transcribing…", value: entry.progress)
        LiveTextView(
          text: entry.liveText, includesTimestamps: entry.options.includesTimestamps)
        cancelButton
      }
    case .finished:
      SavedTranscript(
        library: library, player: player, entry: entry, audio: audio, openingWords: openingWords)
    case .failed:
      unfinished("The transcription failed.")
    case .cancelled:
      unfinished("The transcription was cancelled.")
    case .interrupted:
      unfinished("The transcription was interrupted.")
    }
  }

  /// Show the Tags of `entry`, or where to add the first.
  private func tagsButton(for entry: Entry) -> some View {
    Button(action: onTag) {
      if entry.tags.isEmpty {
        Label("Add Tags", systemImage: "tag")
      } else {
        TagLine(tags: entry.tags)
      }
    }
    .font(.footnote)
    .buttonStyle(.borderless)
  }

  private var cancelButton: some View {
    Button("Cancel", role: .cancel) { library.cancel(id) }
      .buttonStyle(.bordered)
  }

  /// Say why there is no Transcript, and offer to try again.
  private func unfinished(_ explanation: String) -> some View {
    VStack(spacing: 16) {
      Text(explanation)
        .multilineTextAlignment(.center)
      Button("Try Again") { library.tryAgain(id) }
        .buttonStyle(.borderedProminent)
    }
  }
}

/// Show the Transcript of a finished Entry, reading it from disk once.
private struct SavedTranscript: View {
  let library: Library<SpeechModel>
  let player: Player
  let entry: Entry

  /// Where the audio of the Entry is.
  let audio: URL

  let openingWords: String?

  @State private var transcript: Transcript?
  @State private var isUnreadable = false

  var body: some View {
    Group {
      if let transcript {
        TranscriptView(
          transcript: transcript, player: player, recording: .entry(entry.id), file: audio,
          includesTimestamps: entry.options.includesTimestamps, openingWords: openingWords
        ) {
          library.includeTimestamps($0, in: entry.id)
        }
      } else if isUnreadable {
        Text("The saved transcript couldn't be read.")
      } else {
        Color.clear
      }
    }
    .onAppear {
      guard transcript == nil else { return }
      transcript = library.transcript(of: entry.id)
      isUnreadable = transcript == nil
    }
  }
}
