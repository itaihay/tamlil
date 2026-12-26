import SwiftUI
import TamlilCore
import TamlilEngine

/// Name one thing the Library holds, a Folder or an Entry.
enum LibraryContent: Hashable {
  case folder(Folder.ID)
  case entry(Entry.ID)
}

/// A screen of the Library that lies above the main page.
enum OpenPage: Hashable {
  case folder(Folder.ID)
  /// An Entry, with the words to search its Transcript for from the start, if
  /// any.
  case entry(Entry.ID, openingWords: String?)
  /// What Tamlil is made of, which can be opened from any place.
  case about
}

/// Something the person asks for in the list, which may take a dialog or another
/// screen to settle.
enum LibraryRequest {
  case about
  case newFolder
  case rename(LibraryContent)
  case delete(LibraryContent)
  case move(LibraryContent)
  /// Put Tags on this Entry or take them off.
  case tag(Entry.ID)
  /// Change this Tag on every Entry.
  case renameTag(Tag)
  case removeTag(Tag)
}

/// List what is in one place of the Library, the main page or a Folder: its
/// Folders, and below them its Entries, or what a search finds inside it. The
/// main page has the Tags above them, and lists the Entries that have the picked
/// ones instead once there are any.
struct PlaceScreen<Controls: View>: View {
  let library: Library<SpeechModel>

  /// The Folder to list, or `nil` for the main page.
  let place: Folder.ID?

  /// What the person has to be told here, besides what every screen tells them.
  let notices: [NoticeContent]

  /// Whether another screen lies above the list.
  let isHidden: Bool

  /// The Entry the person has just jumped to, wherever it is.
  let highlighted: Entry.ID?

  /// What the search that is on in this place has found, or `nil` while there is
  /// nothing to show for one.
  let results: SearchResults?

  /// What is typed in the search field.
  @Binding var typed: String

  /// Whether the search field is in use.
  @Binding var isSearchPresented: Bool

  /// Whether the person is choosing several rows to do something with.
  @Binding var isSelecting: Bool
  @Binding var selection: Set<LibraryContent>

  /// The Tags that are picked, which are none in a Folder.
  @Binding var picked: Set<Tag.ID>

  let ask: (LibraryRequest) -> Void

  /// What is shown below the list.
  @ViewBuilder let controls: Controls

  /// The notices of every screen, for whether there are any.
  @Environment(\.notices) private var sharedNotices

  var body: some View {
    let isTagged = !picked.isEmpty
    let folders = results == nil && !isTagged ? library.folders(in: place) : []
    let entries =
      results != nil ? [] : isTagged ? library.entries(with: picked) : library.entries(in: place)
    let isEmpty = folders.isEmpty && entries.isEmpty

    ScrollViewReader { list in
      List {
        if !folders.isEmpty {
          Section {
            ForEach(folders) { folder in
              row(of: .folder(folder.id), opening: .folder(folder.id)) {
                FolderRow(folder: folder)
              }
              .listRowBackground(Theme.raised)
              .listRowSeparatorTint(Theme.line)
            }
          }
        }
        if !entries.isEmpty {
          Section {
            ForEach(entries) { entry in
              row(of: .entry(entry.id), opening: .entry(entry.id, openingWords: nil)) {
                EntryRow(
                  entry: entry, found: nil,
                  folderName: isTagged ? library.folderName(of: entry.id) : nil,
                  isOnWash: entry.id == highlighted)
              }
              .listRowBackground(entry.id == highlighted ? Theme.blueWash : Theme.raised)
              .listRowSeparatorTint(Theme.line)
            }
          }
        }
        if let results {
          ForEach(results.entries) { found in
            // One found by its name alone has nothing to search for in its
            // Transcript.
            let words = found.spoken == nil ? nil : results.words.typed
            row(of: .entry(found.id), opening: .entry(found.id, openingWords: words)) {
              EntryRow(
                entry: found.entry, found: found, folderName: found.folderName, isOnWash: false)
            }
            .listRowBackground(Theme.raised)
            .listRowSeparatorTint(Theme.line)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(Theme.paper)
      .overlay {
        if let results {
          if results.entries.isEmpty {
            ContentUnavailableView.search(text: results.words.typed)
              .inks()
          }
        } else if isEmpty, isTagged {
          ContentUnavailableView(
            "No Recordings", systemImage: "tag",
            description: Text("None of your recordings has all of these tags.")
          )
          .inks()
        } else if isEmpty {
          emptyPlace
        }
      }
      .scrollDismissesKeyboard(.immediately)
      .safeAreaInset(edge: .top, spacing: 0) { tagBar }
      .noticesAtTop(notices)
      .safeAreaInset(edge: .bottom) { controls }
      .onChange(of: highlighted) { showHighlighted(in: list) }
      // Until a search has ended and no Tag is picked, the Entry may not be in
      // the list.
      .onChange(of: results == nil && !isTagged) { showHighlighted(in: list) }
      // Asked again on appearing, because a list that is off the screen may not
      // scroll, and the one with the Entry may only now have been opened.
      .onAppear { showHighlighted(in: list) }
    }
    .navigationTitle(library.title(of: place))
    .navigationBarTitleDisplayMode(hasLargeTitle ? .large : .inline)
    .navigationBarBackButtonHidden(isSelecting)
    // Always in view above the list, because Add File takes the bottom.
    .searchable(
      text: $typed, isPresented: $isSearchPresented,
      placement: .navigationBarDrawer(displayMode: .always), prompt: "Names and Transcripts"
    )
    .autocorrectionDisabled()
    .toolbar {
      if isHidden {
        // VoiceOver would find the buttons behind the other screen.
      } else if isSelecting {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { withAnimation { isSelecting = false } }
        }
      } else if results == nil {
        ToolbarItemGroup(placement: .topBarTrailing) {
          // It would not be seen while the Folders are not.
          if !isTagged {
            Button("New Folder", systemImage: "folder.badge.plus") { ask(.newFolder) }
          }
          if !isEmpty {
            Button("Select") {
              selection = []
              withAnimation { isSelecting = true }
            }
          }
          Menu("More", systemImage: "ellipsis") {
            Button("About", systemImage: "info.circle") { ask(.about) }
          }
        }
      }
    }
  }

  /// Whether the title is large, which would disappear behind notices or the row of
  /// Tags.
  private var hasLargeTitle: Bool {
    place == nil && library.tags.isEmpty && notices.isEmpty && sharedNotices.isEmpty
  }

  /// The Tags to pick from, or during a search only the picked ones, since any
  /// other might leave nothing of what was found.
  @ViewBuilder private var tagBar: some View {
    let tags = place == nil ? library.tags(alongside: picked) : []
    let offered = results == nil ? tags : tags.filter { picked.contains($0.id) }
    if !offered.isEmpty {
      TagBar(tags: offered, picked: $picked, ask: ask)
        // What is selected has to stay in the list.
        .disabled(isSelecting)
    }
  }

  private var emptyPlace: some View {
    ContentUnavailableView(
      place == nil ? "No Recordings" : "Empty Folder",
      systemImage: place == nil ? "waveform" : "folder",
      description: Text(
        place == nil
          ? "Tap Add File to transcribe a recording and keep it here."
          : "Tap Add File to transcribe a recording and keep it in this folder.")
    )
    .inks()
  }

  /// Show `label` as the row of `content`, which opens `page` and offers what can be
  /// done to it or, while the person is selecting, adds it to the selection.
  @ViewBuilder private func row(
    of content: LibraryContent, opening page: OpenPage, @ViewBuilder label: () -> some View
  ) -> some View {
    if isSelecting {
      selectableRow(of: content, label: label)
    } else {
      NavigationLink(value: page, label: label)
        .swipeActions {
          // Tinted rather than given the destructive role, with which the row
          // would leave the list before the person has confirmed.
          Button("Delete", systemImage: "trash") { ask(.delete(content)) }
            .tint(Theme.dangerFill)
        }
        .contextMenu {
          Button("Rename", systemImage: "pencil") { ask(.rename(content)) }
          Button("Move", systemImage: "folder") { ask(.move(content)) }
          if case .entry(let id) = content {
            Button("Tags", systemImage: "tag") { ask(.tag(id)) }
          }
          Button("Delete", systemImage: "trash", role: .destructive) { ask(.delete(content)) }
        }
    }
  }

  /// Show `label` with a mark that says whether `content` is selected.
  ///
  /// The selection of `List` itself is not used, because a list that has one
  /// selects a row that is tapped instead of opening it, even when not editing.
  private func selectableRow(
    of content: LibraryContent, @ViewBuilder label: () -> some View
  ) -> some View {
    let isSelected = selection.contains(content)
    let label = label()
    return Button {
      if isSelected { selection.remove(content) } else { selection.insert(content) }
    } label: {
      HStack(spacing: Theme.Distance.besideText) {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(isSelected ? Theme.blue : Theme.faint)
          .accessibilityHidden(true)
        label
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  /// Scroll `list` to the Entry the person has just jumped to, if any.
  private func showHighlighted(in list: ScrollViewProxy) {
    guard let highlighted else { return }
    withAnimation { list.scrollTo(highlighted, anchor: .center) }
  }
}

/// Show one Folder in the list: its name, how many Entries it holds, and
/// whether any of them is underway or needs attention.
private struct FolderRow: View {
  let folder: Folder

  var body: some View {
    HStack {
      FolderLabel(name: folder.name)
      Spacer()
      if folder.hasProblem {
        Image(systemName: "exclamationmark.triangle.fill")
          .foregroundStyle(Theme.warning)
          .accessibilityLabel("Needs attention")
      }
      if folder.isUnderway {
        Image(systemName: "hourglass")
          .foregroundStyle(Theme.violet)
          .accessibilityLabel("Transcribing")
      }
      Text(folder.entryCount, format: .number)
        .foregroundStyle(Theme.ink2)
        .accessibilityLabel(folder.recordingCountText)
    }
  }
}

extension Library {
  /// Return what the screen of `place` is called.
  func title(of place: Folder.ID?) -> String {
    guard let place else { return "Library" }
    return folder(place)?.name ?? ""
  }
}

extension Folder {
  /// How many Entries it holds, in words.
  var recordingCountText: String { Tamlil.recordingCountText(entryCount) }
}

/// Write out how many Entries there are, in words.
func recordingCountText(_ count: Int) -> String {
  count == 1 ? "1 recording" : "\(count) recordings"
}

/// Show one Entry in the list: its name, when it was added, and where its
/// Transcription stands or, if a search found the words in its Transcript, the
/// first line that has them and how often they occur. Below are its Tags, if any,
/// and in a list from several places the name of its Folder.
private struct EntryRow: View {
  let entry: Entry
  let found: FoundEntry?

  /// The name of the Folder it is in, if that is to be shown.
  let folderName: String?

  /// Whether the row has the blue wash behind it, on which the usual inks are too
  /// faint.
  let isOnWash: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
      Text(AttributedString(entry.name, highlighting: found?.nameRanges ?? []))
        .font(Theme.Style.entryName)
        .foregroundStyle(Theme.ink)
      if let spoken = found?.spoken {
        Text(excerpt(of: spoken))
          .font(Theme.Style.foundLine)
          .foregroundStyle(Theme.ink)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
          // The text is Hebrew, so it starts at the right edge whatever the
          // language of the interface around it.
          .environment(\.layoutDirection, .rightToLeft)
      }
      HStack {
        Text(entry.dateAdded, format: .dateTime.day().month().year().hour().minute())
          .foregroundStyle(isOnWash ? Theme.inkOnWash : Theme.ink3)
        Spacer()
        if let count = found?.spoken?.count {
          Text(count == 1 ? "1 match" : "\(count) matches")
        } else {
          Text(entry.state.label)
            .foregroundStyle(entry.state.color ?? details)
        }
      }
      .font(Theme.Style.small)
      .foregroundStyle(details)
      if !entry.tags.isEmpty {
        TagLine(tags: entry.tags)
          .font(Theme.Style.small)
          .foregroundStyle(details)
      }
      if let folderName {
        Label(folderName, systemImage: "folder")
          .font(Theme.Style.small)
          .foregroundStyle(details)
      }
      if entry.state == .transcribing {
        ProgressView(value: entry.progress)
          .tint(Theme.violetFill)
      }
    }
    // Otherwise the line below a row with a labelled icon starts further in.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
  }

  /// The colour of what is said about the Entry below its name.
  private var details: Color { isOnWash ? Theme.inkOnWash : Theme.ink2 }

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
    return AttributedString(time: spoken.firstSegment.prefix(includingTimestamp: true))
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

  /// The colour of that word, or `nil` for a state that is nothing to look at.
  fileprivate var color: Color? {
    switch self {
    case .waiting, .finished: nil
    case .transcribing: Theme.violet
    case .failed, .cancelled, .interrupted: Theme.warning
    }
  }
}
