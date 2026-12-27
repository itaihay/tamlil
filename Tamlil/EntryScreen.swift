import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

/// Show one Entry: the player of its Recording, and below it its Transcript, or where
/// its Transcription stands, with the text recognized so far, and what can be done about
/// it.
struct EntryScreen: View {
  let library: Library<SpeechModel>
  let player: Player
  let id: Entry.ID

  /// The words to open its Transcript or its Summary at, if the person came from a
  /// search that found them there.
  let openingWords: OpeningWords?

  /// Whether a shared Recording is shown above it, which a sheet of its own would hide.
  let isCovered: Bool

  /// Called when the person asks to rename the Entry.
  let onRename: (Entry) -> Void

  /// Called when the person asks to put Tags on the Entry or take them off.
  let onTag: () -> Void

  /// Where the person was in the live text, for the Transcript to open there when it
  /// takes the place of that. Of an Entry that is finished already it is the top.
  @State private var place = ReadingPlace()

  var body: some View {
    if let entry = library.entries.first(where: { $0.id == id }),
      let audio = library.audio(of: id)
    {
      let changes = RecordingHeading.Changes(rename: { onRename(entry) }, tag: onTag)

      Group {
        if let stage = entry.stage {
          TranscriptionPage(
            name: entry.name, stage: stage,
            player: PlayerView(player: player, recording: .entry(id), file: audio),
            includesTimestamps: entry.options.includesTimestamps, place: $place,
            cancel: { library.cancel(id) }, tryAgain: { library.tryAgain(id) }
          ) {
            EntryHeading(library: library, entry: entry, changes: changes)
          }
        } else {
          SavedTranscript(
            library: library, player: player, entry: entry, audio: audio,
            openingWords: openingWords, isCovered: isCovered, openingPlace: place,
            changes: changes)
        }
      }
      .toolbar {
        // What tapping the name offers, for when it is scrolled away.
        ToolbarItem(placement: .topBarTrailing) {
          Menu("More", systemImage: "ellipsis") { ChangeButtons(changes: changes) }
        }
      }
      .background(Theme.paper)
      .noticesAtTop()
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

extension Entry {
  /// What its page shows in place of a Transcript, or `nil` once it is finished.
  fileprivate var stage: TranscriptionStage? {
    switch state {
    case .waiting: .waiting
    case .transcribing: .running(TranscriptionUpdate(fraction: progress, text: liveText))
    case .finished: nil
    case .failed, .cancelled, .interrupted:
      if let standing = state.standing, let symbol = state.symbol {
        .unfinished(standing, symbol: symbol)
      } else {
        nil
      }
    }
  }
}

/// Show what is known of an Entry's Recording as the heading of its page, whatever its
/// Transcription has come to.
private struct EntryHeading: View {
  let library: Library<SpeechModel>
  let entry: Entry
  let changes: RecordingHeading.Changes

  /// When the date was last worded, which decides what today is.
  @State private var now = Date.now

  var body: some View {
    RecordingHeading(
      name: entry.name, details: Text(details), tags: entry.tags, changes: changes
    )
    .keepingToday($now)
  }

  /// When the Recording was added, how long it is, and its Folder if it is in one.
  private var details: String {
    entry.addedText(in: library.folderName(of: entry.id), now: now)
  }
}

/// Show the page of a finished Entry: its Transcript, which is read from disk once, below
/// what is known of the Recording, with its Summary a tap away.
private struct SavedTranscript: View {
  let library: Library<SpeechModel>
  let player: Player
  let entry: Entry

  /// Where the audio of the Entry is.
  let audio: URL

  let openingWords: OpeningWords?

  /// Whether a shared Recording is shown above it.
  let isCovered: Bool

  let openingPlace: ReadingPlace
  let changes: RecordingHeading.Changes

  @State private var transcript: Transcript?
  @State private var isUnreadable = false
  @State private var isShowingSummary = false

  /// Whether the Summary was shown for the words that a search found in it.
  @State private var hasOpenedAtWords = false

  /// Of the page that stands in for a Transcript, which nothing scrolls but the person.
  @State private var position = ScrollPosition(idType: Int.self)

  var body: some View {
    Group {
      if let transcript {
        if transcript.segments.isEmpty || !library.canSummarize {
          view(of: transcript) { EmptyView() }
        } else {
          view(of: transcript) {
            Button {
              isShowingSummary = true
            } label: {
              BarButtonLabel(title: "Summary", symbol: "list.bullet.clipboard")
            }
            .disabled(!entry.canBeSummarized)
          }
          .sheet(isPresented: $isShowingSummary) {
            SummarySheet(source: .entry(entry, in: library), words: writtenWords) {
              isShowingSummary = false
            }
          }
          .onAppear {
            // Once, and not again on coming back from what was opened above this page.
            guard writtenWords != nil, !hasOpenedAtWords else { return }
            hasOpenedAtWords = true
            isShowingSummary = !isCovered
          }
        }
      } else {
        ReadingPage(
          name: entry.name,
          player: PlayerView(player: player, recording: .entry(entry.id), file: audio),
          leaveText: {}, position: $position
        ) {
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
    .onChange(of: isCovered) {
      if isCovered { isShowingSummary = false }
    }
    .onAppear {
      guard transcript == nil else { return }
      transcript = library.transcript(of: entry.id)
      isUnreadable = transcript == nil
    }
  }

  /// The words to search the Transcript for from the start, if any.
  private var spokenWords: String? {
    if case .spoken(let words) = openingWords { words } else { nil }
  }

  /// The words to show the Summary for from the start, if any.
  private var writtenWords: SearchWords? {
    if case .written(let words) = openingWords { SearchWords(words) } else { nil }
  }

  /// Show the `transcript` with these `actions` beside Copy and Share.
  private func view(
    of transcript: Transcript, @ViewBuilder actions: () -> some View
  ) -> some View {
    TranscriptView(
      name: entry.name, transcript: transcript, player: player, recording: .entry(entry.id),
      file: audio,
      includesTimestamps: entry.options.includesTimestamps, openingWords: spokenWords,
      openingPlace: openingPlace,
      includeTimestamps: { library.includeTimestamps($0, in: entry.id) }
    ) {
      heading
    } actions: {
      actions()
    }
  }

  private var heading: some View {
    EntryHeading(library: library, entry: entry, changes: changes)
  }
}
