import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

/// Name one thing the Library holds, a Folder or an Entry.
enum LibraryContent: Hashable {
  case folder(Folder.ID)
  case entry(Entry.ID)
}

extension Set<LibraryContent> {
  /// The Entries among what is selected.
  var entries: Set<Entry.ID> {
    Set<Entry.ID>(compactMap { if case .entry(let id) = $0 { id } else { nil } })
  }

  /// The Folders among what is selected.
  var folders: Set<Folder.ID> {
    Set<Folder.ID>(compactMap { if case .folder(let id) = $0 { id } else { nil } })
  }
}

/// The words by which a search found an Entry, as they were typed, for its page to open
/// where they are.
enum OpeningWords: Hashable {
  /// They were spoken, and its Transcript is searched for them from the start.
  case spoken(String)
  /// They are only in its Summary, which is shown with them highlighted.
  case written(String)
}

/// A screen of the Library that lies above the main page.
enum OpenPage: Hashable {
  case folder(Folder.ID)
  /// The Recording of an Entry or an Unsaved Recording, which has the same id once it is saved,
  /// with the words a search found in its Transcript or its Summary, if any.
  case recording(UUID, openingWords: OpeningWords?)
  /// What Tamlil is made of, which can be opened from any place.
  case about
  /// What applies to all of Tamlil, which can be opened from any place too.
  case settings
  /// How to bring a Recording in from another app, which the empty Library explains.
  case guide(Guide)
}

/// Something the person asks for in the list, which may take a dialog or another
/// screen to settle.
enum LibraryRequest {
  case about
  case settings
  /// Pick a Recording from Files.
  case addFile
  case newFolder
  case rename(LibraryContent)
  case delete(LibraryContent)
  case move(LibraryContent)
  /// Put Tags on this Recording, saved or not, or take them off.
  case tag(UUID)
  /// Change this Tag everywhere.
  case renameTag(Tag)
  case editWords(Tag)
  case removeTag(Tag)
  /// Choose the options of this Unsaved Recording, which is not started.
  case start(UnsavedRecording.ID)
  /// Save or dismiss this Unsaved Recording.
  case save(UnsavedRecording.ID)
  case dismiss(UnsavedRecording.ID)
  /// Save or dismiss every Unsaved Recording.
  case saveAll
  case dismissAll
  /// Do something with everything that is selected.
  case moveSelection
  case tagSelection
  case deleteSelection
}

/// List what is in one place of the Library, the main page or a Folder: its
/// Folders, and below them its Entries, or what a search finds inside it. The
/// main page has the Tags above them, and below those the Unsaved Recordings, and lists the
/// Entries that have the picked Tags instead once there are any. While there is nothing in the
/// whole Library and nothing unsaved, the main page is a welcome.
struct PlaceScreen<Controls: View>: View {
  let library: Library<SpeechModel>
  let unsaved: UnsavedRecordings<SpeechModel>

  /// The Folder to list, or `nil` for the main page.
  let place: Folder.ID?

  /// What the person has to be told here, besides what every screen tells them.
  let notices: [NoticeContent]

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

  /// Whether a file can be added now, which it cannot while the last one is looked up.
  let canAddFile: Bool

  let ask: (LibraryRequest) -> Void

  /// What is shown below the list, above the bar with search and Add.
  @ViewBuilder let controls: Controls

  /// When the dates of the Entries were last worded, which decides what today is.
  @State private var now = Date.now

  /// Whether the list is on screen, and not below an open Entry or Folder.
  @State private var isOnScreen = false

  /// The notice that came while it was not, to be shown on coming back.
  @State private var unseenNotice: NoticeContent.ID?

  /// The notices of every screen, for whether there are any.
  @Environment(\.notices) private var sharedNotices

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if place == nil, library.isEmpty, unsaved.recordings.isEmpty, results == nil {
        welcome
      } else {
        listing
      }
    }
    .keepingToday($now)
  }

  /// Show how to begin, without search, which would have nothing to look through.
  private var welcome: some View {
    WelcomePage(notices: notices, canAddFile: canAddFile, addFile: { ask(.addFile) }) { controls }
      .navigationTitle(library.title(of: place))
      .navigationBarTitleDisplayMode(.large)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) { moreMenu(offersFolder: true) }
      }
      // What was going on in the list ended with its last row, and is not to go on
      // when there is a list again.
      .onAppear {
        typed = ""
        isSearchPresented = false
        isSelecting = false
      }
  }

  /// List what is here, or say that there is nothing.
  @ViewBuilder private var listing: some View {
    let isTagged = !picked.isEmpty
    let folders = results == nil && !isTagged ? library.folders(in: place) : []
    let entries =
      results != nil ? [] : isTagged ? library.entries(with: picked) : library.entries(in: place)
    let isEmpty = folders.isEmpty && entries.isEmpty
    let notSaved = place == nil && results == nil && !isTagged ? unsaved.recordings : []
    let listed = Set(
      folders.map { LibraryContent.folder($0.id) } + entries.map { LibraryContent.entry($0.id) })

    ScrollViewReader { list in
      List {
        // Rows like the rest, and not kept above the list: there they would stay in the way
        // of it in the largest text, and a large title could not be above them.
        if !shownNotices.isEmpty || !offeredTags.isEmpty {
          Section {
            NoticeRows(own: notices)
            tagBar
          }
          .listSectionSeparator(.hidden, edges: .top)
        }
        if !notSaved.isEmpty {
          Section {
            ForEach(notSaved) { unsavedRow(for: $0) }
          } header: {
            notSavedHeader(canSave: notSaved.contains(where: \.canBeSaved))
          }
        }
        if !folders.isEmpty {
          Section {
            ForEach(folders) { folder in
              row(of: .folder(folder.id), opening: .folder(folder.id)) {
                FolderRow(folder: folder, isOnWash: isSelected(.folder(folder.id)))
              }
              .onPage(background: isSelected(.folder(folder.id)) ? Theme.blueWash : Theme.paper)
              .listRowSeparator(folder.id == folders.first?.id ? .hidden : .automatic, edges: .top)
            }
          } header: {
            // Only then, or they would seem to be among what is not saved.
            if !notSaved.isEmpty { header("Folders") }
          }
          .listSectionSeparator(.hidden, edges: .top)
        }
        if !entries.isEmpty {
          Section {
            ForEach(entries) { entry in
              entryRow(
                for: entry, nameRanges: [],
                folderName: isTagged ? library.folderName(of: entry.id) : nil, openingWords: nil)
            }
          } header: {
            header("Recordings")
          }
        }
        if let results, !results.entries.isEmpty {
          foundSection(of: results)
        } else if results != nil || isEmpty && notSaved.isEmpty {
          emptyPage
            .asRow()
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .background(Theme.paper)
      .scrollDismissesKeyboard(.immediately)
      .safeAreaInset(edge: .top, spacing: 0) {
        if results != nil {
          // Nothing but its background, which goes up to the edge of the screen. The system
          // takes the bar away during a search, and rows would run under the clock.
          Color.clear
            .frame(height: 0)
            .background(Theme.paper)
        }
      }
      .safeAreaInset(edge: .bottom) { controls }
      .playingAtBottom()
      .onChange(of: shownNotices.map(\.id)) { old, new in
        // One that comes while the person is further down would not be seen. VoiceOver reads
        // it out, and would lose its place.
        guard !UIAccessibility.isVoiceOverRunning,
          let added = new.first(where: { !old.contains($0) })
        else { return }
        if isOnScreen {
          withSystemAnimation { list.scrollTo(added, anchor: .top) }
        } else {
          unseenNotice = added
        }
      }
      .onChange(of: results?.spokenText) { _, spoken in
        guard let spoken else { return }
        var announcement = AttributedString(spoken)
        // Behind the letters that VoiceOver reads out while the person types.
        announcement.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(announcement).post()
      }
      .onChange(of: highlighted) { showHighlighted(in: list) }
      // Until a search has ended and no Tag is picked, the Entry may not be in
      // the list.
      .onChange(of: results == nil && !isTagged) { showHighlighted(in: list) }
      // Asked again on appearing, because a list that is off the screen may not
      // scroll, and the one with the Entry may only now have been opened.
      .onAppear {
        isOnScreen = true
        if let unseenNotice, shownNotices.contains(where: { $0.id == unseenNotice }) {
          list.scrollTo(unseenNotice, anchor: .top)
        }
        unseenNotice = nil
        showHighlighted(in: list)
      }
      .onDisappear { isOnScreen = false }
    }
    .navigationTitle(isSelecting ? selectionText(selection.count) : library.title(of: place))
    // Large while selecting too, or every row would move as that begins.
    .navigationBarTitleDisplayMode(place == nil ? .large : .inline)
    .navigationBarBackButtonHidden(isSelecting)
    // At the bottom, where `bottomBar` puts it.
    .searchable(
      text: $typed, isPresented: $isSearchPresented, prompt: "Names and Text"
    )
    .autocorrectionDisabled()
    // Its place is taken by what can be done with the selection.
    .toolbar(removing: isSelecting ? .search : nil)
    .toolbar {
      if isSelecting {
        ToolbarItem(placement: .topBarLeading) {
          let isAllSelected = listed.isSubset(of: selection)
          Button(isAllSelected ? "Deselect All" : "Select All") {
            selection = isAllSelected ? [] : listed
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { withSystemAnimation { isSelecting = false } }
        }
      } else {
        // Not once something is typed, which the search field would lose on leaving.
        if results == nil, typed.isEmpty, !isEmpty {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Select") {
              isSearchPresented = false
              selection = []
              withSystemAnimation { isSelecting = true }
            }
          }
        }
        ToolbarItem(placement: .topBarTrailing) { moreMenu(offersFolder: false) }
      }
    }
    // New Folder would not be seen while the Folders are not.
    .toolbar { bottomBar(offersFolder: results == nil && !isTagged) }
  }

  /// Say why nothing is listed, and what to do next.
  private var emptyPage: EmptyPage {
    if let results {
      return EmptyPage(
        title: results.nothingFoundText, symbol: "magnifyingglass",
        advice: searchScope.nothingFoundAdvice)
    } else if !picked.isEmpty {
      return EmptyPage(
        title: picked.count == 1
          ? "No recording has this tag" : "No recording has all of these tags",
        symbol: "tag", advice: "Tap a picked tag above to drop it.")
    } else if place == nil {
      return EmptyPage(
        title: "No recordings yet", symbol: "waveform",
        advice: "To add one, tap Add below, then Add File.")
    } else {
      return EmptyPage(
        title: "This folder is empty", symbol: "folder",
        advice: "To save a new recording here, tap Add below, then Add File. To move one "
          + "here, select it in its own list, then tap Move.")
    }
  }

  /// List what a search has found, below a line on how much that is.
  private func foundSection(of results: SearchResults) -> some View {
    Section {
      // Not a header, which would stay above what was found and take a quarter of the screen
      // in the largest text.
      foundCount(of: results)
        .onPage()
        .listRowSeparator(.hidden, edges: .top)
      ForEach(results.entries) { found in
        let typed = results.words.typed
        // One found by its name alone has nothing to search for in its
        // Transcript.
        if let spoken = found.spoken {
          foundRow(for: found, line: FoundLine(spoken), openingWords: .spoken(typed))
        } else if let written = found.written {
          foundRow(for: found, line: FoundLine(written), openingWords: .written(typed))
        } else {
          entryRow(
            for: found.entry, nameRanges: found.nameRanges, folderName: found.folderName,
            openingWords: nil)
        }
      }
    }
    .listSectionSeparator(.hidden, edges: .top)
  }

  /// Put search and Add in the system's bar at the bottom or, while the person is
  /// selecting, what can be done with the selection.
  @ToolbarContentBuilder
  private func bottomBar(offersFolder: Bool) -> some ToolbarContent {
    if isSelecting {
      // One on each side, for the buttons to stand in the middle.
      ToolbarSpacer(.flexible, placement: .bottomBar)
      ToolbarItemGroup(placement: .bottomBar) { selectionButtons }
      ToolbarSpacer(.flexible, placement: .bottomBar)
    } else {
      // Without this item, the field would go to the top as soon as the bar has a button.
      DefaultToolbarItem(kind: .search, placement: .bottomBar)
      ToolbarSpacer(.flexible, placement: .bottomBar)
      ToolbarItem(placement: .bottomBar) {
        addMenu(offersFolder: offersFolder)
      }
    }
  }

  /// Offer what can be done with everything that is selected.
  @ViewBuilder private var selectionButtons: some View {
    Button {
      ask(.moveSelection)
    } label: {
      BarButtonLabel(title: "Move", symbol: "folder")
    }
    .disabled(selection.isEmpty)
    // Not for a Folder, which cannot have any.
    Button {
      ask(.tagSelection)
    } label: {
      BarButtonLabel(title: "Tags", symbol: "tag")
    }
    .disabled(selection.isEmpty || !selection.folders.isEmpty)
    Button(role: .destructive) {
      ask(.deleteSelection)
    } label: {
      BarButtonLabel(
        title: "Delete", symbol: "trash", color: selection.isEmpty ? Theme.faint : Theme.danger)
    }
    .tint(Theme.danger)
    .disabled(selection.isEmpty)
  }

  private func moreMenu(offersFolder: Bool) -> some View {
    MoreMenu(
      place: place, tag: picked.count == 1 ? library.tags.first { picked.contains($0.id) } : nil,
      offersFolder: offersFolder, ask: ask
    )
    .equatable()
  }

  private func addMenu(offersFolder: Bool) -> some View {
    AddMenu(canAddFile: canAddFile, offersFolder: offersFolder, ask: ask)
      .equatable()
  }

  /// Say how much a search has found, above the list of it.
  private func foundCount(of results: SearchResults) -> some View {
    let layout = typeSize.sideBySide(alignment: .firstTextBaseline)
    return layout {
      Text(recordingCountText(results.entries.count))
        .frame(maxWidth: .infinity, alignment: .leading)
      if let matches = results.matchCountText {
        Text(matches)
      }
    }
    .font(Theme.Style.small)
    .foregroundStyle(Theme.ink2)
    .accessibilityElement(children: .combine)
  }

  /// All notices there are to show here.
  private var shownNotices: [NoticeContent] { sharedNotices + notices }

  /// The Tags to pick from, or during a search only the picked ones, since any
  /// other might leave nothing of what was found. While selecting too there are only
  /// those, to say what is listed.
  private var offeredTags: [Tag] {
    let tags = place == nil ? library.tags(alongside: picked) : []
    return results == nil && !isSelecting ? tags : tags.filter { picked.contains($0.id) }
  }

  /// Show those as a row of the list.
  @ViewBuilder private var tagBar: some View {
    if !offeredTags.isEmpty {
      TagBar(tags: offeredTags, picked: $picked, ask: ask)
        // What is selected has to stay in the list.
        .disabled(isSelecting)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.paper)
    }
  }

  /// What a search from here looks through.
  private var searchScope: SearchScope {
    place != nil ? .folder : picked.isEmpty ? .library : .pickedTags
  }

  private func isSelected(_ content: LibraryContent) -> Bool {
    isSelecting && selection.contains(content)
  }

  /// Show an Entry that was found by the `line` of its Transcript or its Summary.
  private func foundRow(
    for found: FoundEntry, line: FoundLine, openingWords: OpeningWords
  ) -> some View {
    row(of: .entry(found.id), opening: .recording(found.id, openingWords: openingWords)) {
      FoundEntryRow(found: found, line: line, now: now)
    }
    .onPage()
    .navigationLinkIndicatorVisibility(.hidden)
  }

  /// Show `entry` as a row, in a band of its own while its Transcription is running,
  /// except while selecting, when only what is selected stands out.
  private func entryRow(
    for entry: Entry, nameRanges: [Range<String.Index>], folderName: String?,
    openingWords: OpeningWords?
  ) -> some View {
    let isHighlighted = entry.id == highlighted || isSelected(.entry(entry.id))
    let isRunning = entry.isRunning && !isSelecting
    return row(of: .entry(entry.id), opening: .recording(entry.id, openingWords: openingWords)) {
      RecordingRow(
        recording: entry, nameRanges: nameRanges, folderName: folderName,
        now: now, isOnWash: isHighlighted || isRunning)
    }
    .onBand(progress: isRunning ? entry.progress : nil, isHighlighted: isHighlighted)
  }

  /// Show an Unsaved Recording as a row, which looks like that of an Entry and offers to save or
  /// dismiss it. One that is not started opens the screen that asks for its options, and any other
  /// its page. While the person is selecting it is only there to be seen.
  @ViewBuilder private func unsavedRow(for recording: UnsavedRecording) -> some View {
    let isRunning = recording.isRunning && !isSelecting
    let label = RecordingRow(recording: recording, now: now, isOnWash: isRunning)
    Group {
      if isSelecting {
        label
      } else {
        Group {
          if recording.state == .notStarted {
            Button {
              ask(.start(recording.id))
            } label: {
              label
                .contentShape(.rect)
            }
          } else {
            NavigationLink(value: OpenPage.recording(recording.id, openingWords: nil)) { label }
          }
        }
        .swipeActions {
          // Tinted for the reason that Delete is.
          Button("Dismiss", systemImage: "trash") { ask(.dismiss(recording.id)) }
            .tint(Theme.dangerFill)
        }
        .contextMenu {
          if recording.canBeSaved {
            // One that is not started has no page that offers it.
            Button("Save to Library", systemImage: "square.and.arrow.down") {
              ask(.save(recording.id))
            }
          }
          Button("Tags", systemImage: "tag") { ask(.tag(recording.id)) }
          Button("Dismiss", systemImage: "trash", role: .destructive) {
            ask(.dismiss(recording.id))
          }
        }
      }
    }
    .onBand(progress: isRunning ? recording.progress : nil)
  }

  /// Name a section of the list.
  private func header(_ title: String) -> some View {
    Text(title)
      .foregroundStyle(Theme.ink2)
  }

  /// Name the section of the Unsaved Recordings, with what can be done with all of them.
  /// `canSave` says whether any of them can be saved.
  private func notSavedHeader(canSave: Bool) -> some View {
    HStack(spacing: Theme.Distance.besideText) {
      header("Not Saved")
        // The menu beside it is no part of the heading.
        .accessibilityAddTraits(.isHeader)
        .frame(maxWidth: .infinity, alignment: .leading)
      NotSavedMenu(canSave: canSave, ask: ask)
        .equatable()
        // Not taken away, or every row would move as selecting begins.
        .disabled(isSelecting)
    }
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
    let isSelected = isSelected(content)
    let label = label()
    return Button {
      if isSelected { selection.remove(content) } else { selection.insert(content) }
    } label: {
      HStack(spacing: Theme.Distance.besideText) {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
          .imageScale(.large)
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
    withSystemAnimation { list.scrollTo(highlighted, anchor: .center) }
  }
}

/// Offer what is seldom needed, in the bar at the top.
///
/// What can be done with the open Folder or the one picked Tag is here too, or it could be
/// reached only by touching and holding its row or its chip.
///
/// This, `AddMenu` and `NotSavedMenu` are made anew only when what they offer is another. The
/// list around them is with every Block that is transcribed, several times a second, and a menu
/// that is open should not be. `ask` does the same each time.
private struct MoreMenu: View, Equatable {
  let place: Folder.ID?

  /// The one Tag that is picked, if it is one.
  let tag: Tag?

  /// Whether to offer New Folder, for the welcome, which has no other place for it.
  let offersFolder: Bool

  let ask: (LibraryRequest) -> Void

  nonisolated static func == (one: MoreMenu, other: MoreMenu) -> Bool {
    one.place == other.place && one.tag == other.tag && one.offersFolder == other.offersFolder
  }

  var body: some View {
    Menu("More", systemImage: "ellipsis") {
      if offersFolder {
        Button("New Folder", systemImage: "folder.badge.plus") { ask(.newFolder) }
      }
      if let place {
        Button("Rename Folder", systemImage: "pencil") { ask(.rename(.folder(place))) }
      }
      if let tag {
        Button("Rename Tag", systemImage: "pencil") { ask(.renameTag(tag)) }
        Button("Edit Tag Words", systemImage: "text.badge.plus") { ask(.editWords(tag)) }
        Button("Remove Tag", systemImage: "trash", role: .destructive) { ask(.removeTag(tag)) }
      }
      Button("Settings", systemImage: "gearshape") { ask(.settings) }
      Button("About", systemImage: "info.circle") { ask(.about) }
    }
  }
}

/// Offer what can be added to the open place.
private struct AddMenu: View, Equatable {
  /// Whether a file can be added now.
  let canAddFile: Bool

  let offersFolder: Bool
  let ask: (LibraryRequest) -> Void

  nonisolated static func == (one: AddMenu, other: AddMenu) -> Bool {
    one.canAddFile == other.canAddFile && one.offersFolder == other.offersFolder
  }

  var body: some View {
    Menu("Add", systemImage: "plus") {
      Button("Add File", systemImage: "waveform.badge.plus") { ask(.addFile) }
        .disabled(!canAddFile)
      if offersFolder {
        Button("New Folder", systemImage: "folder.badge.plus") { ask(.newFolder) }
      }
    }
  }
}

/// Offer what can be done with all Unsaved Recordings at once, beside the heading of their list.
private struct NotSavedMenu: View, Equatable {
  /// Whether any of them can be saved, which a file that is not audio cannot.
  let canSave: Bool

  let ask: (LibraryRequest) -> Void

  nonisolated static func == (one: NotSavedMenu, other: NotSavedMenu) -> Bool {
    one.canSave == other.canSave
  }

  var body: some View {
    Menu {
      Button("Save All", systemImage: "square.and.arrow.down") { ask(.saveAll) }
        .disabled(!canSave)
      Button("Dismiss All", systemImage: "trash", role: .destructive) { ask(.dismissAll) }
    } label: {
      // Named apart from the menu at the top, which VoiceOver calls "More".
      Label("Save or Dismiss All", systemImage: "ellipsis")
        .labelStyle(.iconOnly)
        .frame(
          minWidth: Theme.Distance.touchTarget, minHeight: Theme.Distance.touchTarget,
          alignment: .trailing
        )
        .contentShape(.rect)
    }
  }
}

extension View {
  /// Lay out a row of the plain list that lies on the page without a card.
  func onPage() -> some View {
    onPage(background: Theme.paper)
  }

  /// The same for a row that may have something else than the page behind it.
  func onPage(background: some View) -> some View {
    listRowInsets(
      EdgeInsets(
        top: Theme.Distance.rowPadding, leading: Theme.Distance.pageMargin,
        bottom: Theme.Distance.rowPadding, trailing: Theme.Distance.pageMargin)
    )
    .listRowSeparatorTint(Theme.line)
    .listRowBackground(background)
  }

  /// The same for the row of a Recording, which lies in a band of its own while that is being
  /// transcribed: `progress` says how far, and is `nil` otherwise.
  fileprivate func onBand(progress: Double?, isHighlighted: Bool = false) -> some View {
    onPage(background: RecordingBackground(progress: progress, isHighlighted: isHighlighted))
      // The end of the row is where its state is.
      .navigationLinkIndicatorVisibility(.hidden)
      .listRowSeparator(progress == nil ? .automatic : .hidden)
  }
}

extension View {
  /// Set `now`, by which dates are worded, again whenever another day begins: what was today
  /// is yesterday from midnight on. The system also tells of it on return to the app, if the
  /// day has changed since it was left.
  func keepingToday(_ now: Binding<Date>) -> some View {
    onReceive(
      NotificationCenter.default.publisher(
        for: UIApplication.significantTimeChangeNotification)
    ) { _ in now.wrappedValue = .now }
  }
}

extension Library {
  /// Return what the screen of `place` is called.
  func title(of place: Folder.ID?) -> String {
    guard let place else { return "Library" }
    return folder(place)?.name ?? ""
  }
}
