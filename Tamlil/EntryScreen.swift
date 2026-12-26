import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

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
      let changes = RecordingHeading.Changes(rename: { onRename(entry) }, tag: onTag)

      Group {
        if entry.state == .finished {
          SavedTranscript(
            library: library, entry: entry, openingWords: openingWords, changes: changes)
        } else {
          VStack(spacing: Theme.Distance.parts) {
            TagsButton(tags: entry.tags, action: onTag)
            content(of: entry)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
          .padding(Theme.Distance.inset)
          .navigationTitle(entry.name)
          // What tapping the name opens.
          .toolbarTitleMenu { ChangeButtons(changes: changes) }
        }
      }
      .background(Theme.paper)
      .noticesAtTop()
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  /// Show where a Transcription that has not finished stands.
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
      // Has a page of its own.
      EmptyView()
    case .failed:
      unfinished("The transcription failed.")
    case .cancelled:
      unfinished("The transcription was cancelled.")
    case .interrupted:
      unfinished("The transcription was interrupted.")
    }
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

/// Show the page of a finished Entry: its Transcript, which is read from disk once, below
/// what is known of the Recording.
private struct SavedTranscript: View {
  let library: Library<SpeechModel>
  let entry: Entry
  let openingWords: String?
  let changes: RecordingHeading.Changes

  @State private var transcript: Transcript?
  @State private var isUnreadable = false

  /// When the date in the heading was last worded, which decides what today is.
  @State private var now = Date.now

  /// Of the page that stands in for a Transcript, which nothing scrolls but the person.
  @State private var position = ScrollPosition(idType: Int.self)

  var body: some View {
    Group {
      if let transcript {
        TranscriptView(
          name: entry.name, transcript: transcript,
          includesTimestamps: entry.options.includesTimestamps, openingWords: openingWords,
          includeTimestamps: { library.includeTimestamps($0, in: entry.id) }
        ) {
          heading
        }
      } else {
        ReadingPage(name: entry.name, position: $position) {
          heading
        } underHeading: {
          EmptyView()
        } content: {
          if isUnreadable {
            EmptyPage(
              title: "The saved transcript couldn't be read",
              symbol: "exclamationmark.triangle",
              advice: "The recording itself is still in the Library.", symbolColor: Theme.warning)
          }
        }
      }
    }
    .toolbar {
      // What tapping the name offers, for when it is scrolled away.
      ToolbarItem(placement: .topBarTrailing) {
        Menu("More", systemImage: "ellipsis") { ChangeButtons(changes: changes) }
      }
    }
    .onAppear {
      guard transcript == nil else { return }
      transcript = library.transcript(of: entry.id)
      isUnreadable = transcript == nil
    }
    // What was today is yesterday from midnight on.
    .onReceive(
      NotificationCenter.default.publisher(
        for: UIApplication.significantTimeChangeNotification)
    ) { _ in now = .now }
  }

  private var heading: some View {
    RecordingHeading(
      name: entry.name, details: Text(details), tags: entry.tags, changes: changes)
  }

  /// When the Recording was added, how long it is, and its Folder if it is in one.
  private var details: String {
    let added = entry.addedText(now: now)
    // Isolated, or a Hebrew name would be mixed up with what is around it.
    return library.folderName(of: entry.id).map { "\(added) · \u{2068}\($0)\u{2069}" } ?? added
  }
}
