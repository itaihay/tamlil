import SwiftUI
import TamlilCore
import TamlilEngine
import UniformTypeIdentifiers

/// List the Entries of the Library, or those that a search finds, and let a
/// person add a Recording to it from Files, choosing the options for its
/// Transcription first, or rename or delete an Entry.
struct LibraryScreen: View {
  /// One row of the list.
  private struct Row: Identifiable {
    let entry: Entry

    /// Why the Entry is listed, if that is because a search found it.
    var found: FoundEntry?

    /// What tapping the row opens.
    let destination: OpenEntry

    var id: Entry.ID { entry.id }
  }

  /// An Entry that is open.
  private struct OpenEntry: Hashable {
    let id: Entry.ID

    /// The words to search its Transcript for from the start, if any.
    var openingWords: String?
  }

  /// Something the person has to be told about a file they added, or an Entry
  /// they wanted to delete.
  private struct Notice: Identifiable {
    let id = UUID()

    /// The name of the file or, if there is none, of the Entry.
    let name: String

    let reason: Reason
  }

  /// Why nothing was saved of a file the person added, or nothing deleted.
  private enum Reason {
    /// This Entry already holds the file.
    case alreadySaved(Entry.ID)
    case notAdded(AdditionFailure)
    /// This Entry could not be deleted.
    case notDeleted(Entry.ID)

    /// The Entry it is about, without which there is nothing left to say.
    var entry: Entry.ID? {
      switch self {
      case .alreadySaved(let id), .notDeleted(let id): id
      case .notAdded: nil
      }
    }
  }

  let library: Library<SpeechModel>

  /// Whether another screen lies above this one, which the files picker would
  /// hide. A file still on its way into the Library by then is dropped, unless
  /// its Transcription was already started.
  let isCovered: Bool

  /// What the person has to be told about an Entry that kept its old name, for
  /// the main screen to show, since they may be on any screen of the Library.
  @Binding var renameFailure: String?

  /// The Entry the person has just jumped to, from this screen or from the
  /// Transcript of a shared Recording. Setting it is what shows the Entry in
  /// the list, and it is set back to `nil` a moment later.
  @Binding var highlighted: Entry.ID?

  /// Called when the person goes on to add a file.
  let onAddFile: () -> Void

  @State private var isChoosing = false

  /// The picked file being looked up in the Library, until it is known whether
  /// it is there already.
  @State private var checking: PickedRecording?

  /// The picked file whose options the person is to choose.
  @State private var chosen: PickedRecording?

  /// How many files are being copied into the Library.
  @State private var additionsUnderway = 0

  @State private var notices: [Notice] = []

  @State private var isRenaming = false

  /// The Entry being renamed, as it was when the dialog opened.
  @State private var renamed: Entry?

  /// The name as edited in the dialog.
  @State private var newName = ""

  /// The Entry that is open, if any.
  @State private var path: [OpenEntry] = []

  /// What is typed in the search field.
  @State private var typed = ""

  /// Whether the search field is in use.
  @State private var isSearchPresented = false

  @State private var isConfirmingDeletion = false

  /// The Entry the person was last asked about deleting. It outlasts the
  /// question, which would otherwise lose its name while it disappears.
  @State private var deletionCandidate: Entry?

  /// The picked file whose options are on screen. One that was looked up while
  /// the person had a dialog open waits for them to close it, so that a name
  /// they are typing is not lost.
  private var offered: PickedRecording? {
    isRenaming || isConfirmingDeletion ? nil : chosen
  }

  /// Whether the options or another screen lie above the list, where a dialog
  /// about an Entry would have no place. A menu opened before that may still
  /// ask for one.
  private var isListHidden: Bool { isCovered || offered != nil }

  /// What the search has found, or every Entry while there is none.
  private func rows(for results: SearchResults?) -> [Row] {
    guard let results else {
      return library.entries.map { Row(entry: $0, destination: OpenEntry(id: $0.id)) }
    }
    return results.entries.map { found in
      // One found by its name alone has nothing to search for in its Transcript.
      let words = found.spoken == nil ? nil : results.words.typed
      return Row(
        entry: found.entry, found: found,
        destination: OpenEntry(id: found.id, openingWords: words))
    }
  }

  var body: some View {
    // Asked for once, because it is put together anew each time.
    let results = library.searchResults
    NavigationStack(path: $path) {
      ScrollViewReader { list in
        List(rows(for: results)) { row in
          let entry = row.entry
          NavigationLink(value: row.destination) { EntryRow(entry: entry, found: row.found) }
            .listRowBackground(entry.id == highlighted ? Color.accentColor.opacity(0.25) : nil)
            .swipeActions {
              // Tinted rather than given the destructive role, with which the
              // row would leave the list before the person has confirmed.
              Button("Delete", systemImage: "trash") { confirmDeletion(of: entry) }
                .tint(.red)
            }
            .contextMenu {
              Button("Rename", systemImage: "pencil") { startRenaming(entry) }
              Button("Delete", systemImage: "trash", role: .destructive) {
                confirmDeletion(of: entry)
              }
            }
        }
        .overlay {
          if let results {
            if results.entries.isEmpty {
              ContentUnavailableView.search(text: results.words.typed)
            }
          } else if library.entries.isEmpty {
            emptyLibrary
          }
        }
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom) {
          if results == nil || hasNews { controls }
        }
        .onChange(of: highlighted) { showHighlighted(in: list) }
        // Until a search has ended, the Entry may not be in the list.
        .onChange(of: results == nil) { showHighlighted(in: list) }
        // Asked again on coming back from an Entry, because a list that is off
        // the screen may not scroll.
        .onAppear { showHighlighted(in: list) }
      }
      .navigationTitle("Library")
      // Always in view above the list, because Add File takes the bottom.
      .searchable(
        text: $typed, isPresented: $isSearchPresented,
        placement: .navigationBarDrawer(displayMode: .always), prompt: "Names and Transcripts"
      )
      .autocorrectionDisabled()
      .navigationDestination(for: OpenEntry.self) {
        EntryScreen(
          library: library, id: $0.id, openingWords: $0.openingWords, onRename: startRenaming)
      }
    }
    .onChange(of: typed) { library.search(for: typed) }
    .accessibilityHidden(offered != nil)
    // Laid over the list rather than presented, because a presentation is lost
    // when the files picker is still on its way out.
    .overlay {
      if let offered {
        TranscriptionOptionsScreen(name: offered.name) { options in
          start(offered, options: options)
        } cancel: {
          chosen = nil
        }
        .background(.background)
      }
    }
    .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.mpeg4Audio, .mp3, .wav]) {
      result in
      guard case .success(let recording) = result else { return }
      let picked = PickedRecording(recording)
      checking = picked
      Task { await check(picked) }
    }
    .alert("Rename", isPresented: $isRenaming, presenting: renamed) { entry in
      TextField("Name", text: $newName)
      Button("Cancel", role: .cancel) {}
      Button("Save") { rename(entry) }
        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    .alert(deletionQuestion, isPresented: $isConfirmingDeletion, presenting: deletionCandidate) {
      entry in
      Button("Delete", role: .destructive) { delete(entry) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("Its audio and transcript will be removed from Tamlil. This can't be undone.")
    }
    .onChange(of: isListHidden) {
      // The keyboard of a search, here or in an open Entry, would stay above
      // whatever covers it.
      guard isListHidden else { return }
      UIApplication.shared.sendAction(
        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    .onChange(of: isCovered) {
      guard isCovered else { return }
      isChoosing = false
      checking = nil
      chosen = nil
      isRenaming = false
      isConfirmingDeletion = false
    }
    .onChange(of: library.entries.map(\.id)) { _, remaining in
      // Nothing may lead to an Entry that was deleted, or go on showing it.
      path.removeAll { !remaining.contains($0.id) }
      notices.removeAll { notice in
        notice.reason.entry.map { !remaining.contains($0) } ?? false
      }
      if let renamed, !remaining.contains(renamed.id) { isRenaming = false }
    }
    .onChange(of: highlighted) {
      guard highlighted != nil else { return }
      // The Entry is shown in the list, which another one may be covering, or
      // a search may have left it out of.
      path = []
      typed = ""
      isSearchPresented = false
    }
    .task(id: highlighted) {
      guard highlighted != nil else { return }
      // Cancelled when another Entry is highlighted, which then has its own
      // two seconds.
      guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      withAnimation { highlighted = nil }
    }
  }

  private var emptyLibrary: some View {
    ContentUnavailableView(
      "No Recordings", systemImage: "waveform",
      description: Text("Tap Add File to transcribe a recording and keep it here."))
  }

  /// Whether there is anything to say about files being added or already added.
  /// During a search nothing else is shown below the list, which leaves the room
  /// to what was found.
  private var hasNews: Bool {
    !notices.isEmpty || checking != nil || additionsUnderway > 0
  }

  /// Offer **Add File**, unless a search is on, below whatever there is to say
  /// about files already added.
  private var controls: some View {
    VStack(spacing: 12) {
      ForEach(notices) { notice in
        NoticeLine(text: text(of: notice)) {
          dismiss(notice)
        } actions: {
          if case .alreadySaved(let existing) = notice.reason {
            Button("Jump to Entry") {
              dismiss(notice)
              highlighted = existing
            }
          }
        }
      }
      if checking != nil {
        ProgressView("Checking…")
      } else if additionsUnderway > 0 {
        ProgressView("Adding…")
      }
      if !library.isSearching {
        Button("Add File") {
          notices = []
          onAddFile()
          isChoosing = true
        }
        .buttonStyle(.borderedProminent)
        .disabled(checking != nil)
      } else if library.searchResults == nil {
        ProgressView("Searching…")
      }
    }
    .frame(maxWidth: .infinity)
    .padding()
    .background(.bar)
  }

  /// Scroll `list` to the Entry the person has just jumped to, if any.
  private func showHighlighted(in list: ScrollViewProxy) {
    guard let highlighted else { return }
    withAnimation { list.scrollTo(highlighted, anchor: .center) }
  }

  /// The title of the question asked before an Entry is deleted.
  private var deletionQuestion: String {
    "Delete “\(deletionCandidate?.name ?? "")”?"
  }

  private func confirmDeletion(of entry: Entry) {
    guard !isListHidden else { return }
    deletionCandidate = entry
    isConfirmingDeletion = true
  }

  /// Delete `entry` from the Library, and say so if it could not be.
  private func delete(_ entry: Entry) {
    do {
      try withAnimation { try library.delete(entry.id) }
    } catch {
      notices.append(Notice(name: entry.name, reason: .notDeleted(entry.id)))
    }
  }

  private func dismiss(_ notice: Notice) {
    notices.removeAll { $0.id == notice.id }
  }

  /// Say what `notice` is about, with the name its Entry has by now.
  private func text(of notice: Notice) -> String {
    let entry = library.entries.first { $0.id == notice.reason.entry }
    let entryName = entry?.name ?? notice.name
    switch notice.reason {
    case .alreadySaved:
      return entryName == notice.name
        ? "“\(notice.name)” is already in the Library."
        : "“\(notice.name)” is already in the Library, as “\(entryName)”."
    case .notAdded(let failure):
      return "“\(notice.name)” wasn't added. \(failure.message)"
    case .notDeleted:
      return "“\(entryName)” couldn't be deleted."
    }
  }

  /// Open the dialog that renames `entry`, with its present name filled in.
  private func startRenaming(_ entry: Entry) {
    guard !isListHidden else { return }
    renameFailure = nil
    renamed = entry
    newName = entry.name
    isRenaming = true
  }

  /// Give `entry` the name in the dialog, and say so if it couldn't be saved.
  private func rename(_ entry: Entry) {
    guard !library.rename(entry.id, to: newName) else { return }
    renameFailure = "“\(entry.name)” wasn't renamed. Check that there is enough free space."
  }

  /// Go on to the options for `picked`, or say that the Library has it already.
  private func check(_ picked: PickedRecording) async {
    let existing = await library.entry(holding: picked.file)
    // Dropped meanwhile, for a Recording shared from another app.
    guard checking === picked else { return }
    checking = nil
    if let existing {
      notices.append(Notice(name: picked.name, reason: .alreadySaved(existing.id)))
    } else {
      chosen = picked
    }
  }

  /// Add `picked` with the `options` the person settled on, which the next
  /// Recording starts out from.
  private func start(_ picked: PickedRecording, options: TranscriptionOptions) {
    TranscriptionOptions.lastChosen = options
    chosen = nil
    Task { await add(picked, options: options) }
  }

  /// Add `picked` to the Library, and say so if nothing new was saved.
  private func add(_ picked: PickedRecording, options: TranscriptionOptions) async {
    // The file can be read only while `picked` exists, and the addition may
    // have to wait for another before it reads it.
    defer { withExtendedLifetime(picked) {} }
    additionsUnderway += 1
    defer { additionsUnderway -= 1 }

    switch await library.add(picked.file, options: options) {
    case .added:
      break
    case .alreadySaved(let entry):
      notices.append(Notice(name: picked.name, reason: .alreadySaved(entry.id)))
    case .failed(let failure):
      notices.append(Notice(name: picked.name, reason: .notAdded(failure)))
    }
  }
}

/// Show one Entry in the list: its name, when it was added, and where its
/// Transcription stands or, if a search found the words in its Transcript, the
/// first line that has them and how often they occur.
private struct EntryRow: View {
  let entry: Entry
  let found: FoundEntry?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(AttributedString(entry.name, highlighting: found?.nameRanges ?? []))
      if let spoken = found?.spoken {
        Text(excerpt(of: spoken))
          .font(.callout)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
          // The text is Hebrew, so it starts at the right edge whatever the
          // language of the interface around it.
          .environment(\.layoutDirection, .rightToLeft)
      }
      HStack {
        Text(entry.dateAdded, format: .dateTime.day().month().year().hour().minute())
        Spacer()
        if let count = found?.spoken?.count {
          Text(count == 1 ? "1 match" : "\(count) matches")
        } else {
          Text(entry.state.label)
        }
      }
      .font(.footnote)
      .foregroundStyle(.secondary)
      if entry.state == .transcribing {
        ProgressView(value: entry.progress)
      }
    }
  }

  /// Write out the line in which the first Match begins, leaving out words at
  /// its start if they would push the Match out of the two lines there are.
  private func excerpt(of spoken: SpokenMatches) -> AttributedString {
    let text = spoken.firstSegment.text
    let match = spoken.range.lowerBound
    var start = text.startIndex
    if let earliest = text.index(match, offsetBy: -30, limitedBy: start), earliest > start {
      let space = text[earliest..<match].firstIndex(of: " ")
      start = space.map { text.index(after: $0) } ?? match
    }
    return AttributedString(spoken.firstSegment.prefix(includingTimestamp: true))
      + AttributedString(start > text.startIndex ? "…" : "")
      + AttributedString(text, from: start, highlighting: [spoken.range])
  }
}

extension Entry.State {
  /// The word or two that a row shows for this state.
  fileprivate var label: String {
    switch self {
    case .waiting: "Waiting"
    case .transcribing: "Transcribing…"
    case .finished: "Finished"
    case .failed: "Failed"
    case .cancelled: "Cancelled"
    case .interrupted: "Interrupted"
    }
  }
}
