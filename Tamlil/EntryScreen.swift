import SwiftUI
import TamlilCore
import TamlilEngine

/// Show one Entry: its Transcript, or where its Transcription stands, with the
/// text recognized so far, and what can be done about it.
struct EntryScreen: View {
  let library: Library<SpeechModel>
  let id: Entry.ID

  /// The words to search its Transcript for from the start, if the person came
  /// from a search that found them there.
  let openingWords: String?

  /// Called when the person asks to rename the Entry.
  let onRename: (Entry) -> Void

  /// Called when the person asks to put Tags on the Entry or take them off.
  let onTag: () -> Void

  var body: some View {
    if let entry = library.entries.first(where: { $0.id == id }) {
      VStack(spacing: Theme.Distance.parts) {
        tagsButton(for: entry)
        content(of: entry)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .padding(Theme.Distance.inset)
      .background(Theme.paper)
      .noticesAtTop()
      .navigationTitle(entry.name)
      .navigationBarTitleDisplayMode(.inline)
      // What tapping the name opens.
      .toolbarTitleMenu {
        Button("Rename", systemImage: "pencil") { onRename(entry) }
        Button("Tags", systemImage: "tag", action: onTag)
      }
    }
  }

  @ViewBuilder private func content(of entry: Entry) -> some View {
    switch entry.state {
    case .waiting:
      VStack(spacing: Theme.Distance.parts) {
        Text("Waiting to be transcribed.")
          .foregroundStyle(Theme.ink)
        cancelButton
      }
    case .transcribing:
      VStack(spacing: Theme.Distance.parts) {
        ProgressView("Transcribing…", value: entry.progress)
          .inks()
          .tint(Theme.violetFill)
        LiveTextView(
          text: entry.liveText, includesTimestamps: entry.options.includesTimestamps)
        cancelButton
      }
    case .finished:
      SavedTranscript(library: library, entry: entry, openingWords: openingWords)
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
    .font(Theme.Style.small)
    .buttonStyle(.borderless)
  }

  private var cancelButton: some View {
    Button("Cancel", role: .cancel) { library.cancel(id) }
      .quietButtons()
  }

  /// Say why there is no Transcript, and offer to try again.
  private func unfinished(_ explanation: String) -> some View {
    VStack(spacing: Theme.Distance.parts) {
      Text(explanation)
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.center)
      Button("Try Again") { library.tryAgain(id) }
        .buttonStyle(ProminentButtonStyle())
    }
  }
}

/// Show the Transcript of a finished Entry, reading it from disk once.
private struct SavedTranscript: View {
  let library: Library<SpeechModel>
  let entry: Entry
  let openingWords: String?

  @State private var transcript: Transcript?
  @State private var isUnreadable = false

  var body: some View {
    Group {
      if let transcript {
        TranscriptView(
          transcript: transcript, includesTimestamps: entry.options.includesTimestamps,
          openingWords: openingWords
        ) {
          library.includeTimestamps($0, in: entry.id)
        }
      } else if isUnreadable {
        Text("The saved transcript couldn't be read.")
          .foregroundStyle(Theme.ink)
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
