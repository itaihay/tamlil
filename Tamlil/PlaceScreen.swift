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

/// A screen of the Library that lies above the main page.
enum OpenPage: Hashable {
  case folder(Folder.ID)
  /// An Entry, with the words to search its Transcript for from the start, if
  /// any.
  case entry(Entry.ID, openingWords: String?)
  /// What Tamlil is made of, which can be opened from any place.
  case about
  /// How to bring a Recording in from another app, which the empty Library explains.
  case guide(Guide)
}

/// Something the person asks for in the list, which may take a dialog or another
/// screen to settle.
enum LibraryRequest {
  case about
  /// Pick a Recording from Files.
  case addFile
  case newFolder
  case rename(LibraryContent)
  case delete(LibraryContent)
  case move(LibraryContent)
  /// Put Tags on this Entry or take them off.
  case tag(Entry.ID)
  /// Change this Tag on every Entry.
  case renameTag(Tag)
  case removeTag(Tag)
  /// Do something with everything that is selected.
  case moveSelection
  case tagSelection
  case deleteSelection
}

/// List what is in one place of the Library, the main page or a Folder: its
/// Folders, and below them its Entries, or what a search finds inside it. The
/// main page has the Tags above them, and lists the Entries that have the picked
/// ones instead once there are any. While there is nothing in the whole Library, the
/// main page is a welcome.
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
      if place == nil, library.isEmpty, results == nil {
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
        if !isHidden {
          ToolbarItem(placement: .topBarTrailing) { moreMenu(offersFolder: true) }
        }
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
    let listed = Set(
      folders.map { LibraryContent.folder($0.id) } + entries.map { LibraryContent.entry($0.id) })

    ScrollViewReader { list in
      List {
        // Rows like the rest, and not kept above the list: there they would stay in the way
        // of it in the largest text, and a large title could not be above them.
        if !shownNotices.isEmpty || !offeredTags.isEmpty || !folders.isEmpty {
          Section {
            NoticeRows(own: notices)
            tagBar
            ForEach(folders) { folder in
              row(of: .folder(folder.id), opening: .folder(folder.id)) {
                FolderRow(folder: folder, isOnWash: isSelected(.folder(folder.id)))
              }
              .onPage()
              .listRowSeparator(folder.id == folders.first?.id ? .hidden : .automatic, edges: .top)
              .listRowBackground(isSelected(.folder(folder.id)) ? Theme.blueWash : Theme.paper)
            }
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
            Text("Recordings")
              .foregroundStyle(Theme.ink2)
          }
        }
        if let results, !results.entries.isEmpty {
          foundSection(of: results)
        } else if results != nil || isEmpty {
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
      text: $typed, isPresented: $isSearchPresented, prompt: "Names and Transcripts"
    )
    .autocorrectionDisabled()
    // Its place is taken by what can be done with the selection.
    .toolbar(removing: isSelecting ? .search : nil)
    .toolbar {
      if isHidden {
        // VoiceOver would find the buttons behind the other screen.
      } else if isSelecting {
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
        title: "No recording has all of these tags", symbol: "tag",
        advice: "Tap a picked tag above to drop it.")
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
        .listRowBackground(Theme.paper)
      ForEach(results.entries) { found in
        // One found by its name alone has nothing to search for in its
        // Transcript.
        if let spoken = found.spoken {
          let page = OpenPage.entry(found.id, openingWords: results.words.typed)
          row(of: .entry(found.id), opening: page) {
            FoundEntryRow(found: found, spoken: spoken, now: now)
          }
          .onPage()
          .navigationLinkIndicatorVisibility(.hidden)
          .listRowBackground(Theme.paper)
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
      if !isHidden {
        // One on each side, for the buttons to stand in the middle.
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItemGroup(placement: .bottomBar) { selectionButtons }
        ToolbarSpacer(.flexible, placement: .bottomBar)
      }
    } else {
      // There even while the list is hidden, since a field that is taken out of the bar
      // would lose what is being typed. Without this item, the field would go to the top
      // as soon as the bar has a button.
      DefaultToolbarItem(kind: .search, placement: .bottomBar)
      if !isHidden {
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
          addMenu(offersFolder: offersFolder)
        }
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

  /// Offer what is seldom needed. `offersFolder` is for the welcome, which has no other
  /// place for New Folder.
  ///
  /// What can be done with the open Folder or the one picked Tag is here too, or it could be
  /// reached only by touching and holding its row or its chip.
  private func moreMenu(offersFolder: Bool) -> some View {
    Menu("More", systemImage: "ellipsis") {
      if offersFolder {
        Button("New Folder", systemImage: "folder.badge.plus") { ask(.newFolder) }
      }
      if let place {
        Button("Rename Folder", systemImage: "pencil") { ask(.rename(.folder(place))) }
      }
      if picked.count == 1, let tag = library.tags.first(where: { picked.contains($0.id) }) {
        Button("Rename Tag", systemImage: "pencil") { ask(.renameTag(tag)) }
        Button("Remove Tag", systemImage: "trash", role: .destructive) { ask(.removeTag(tag)) }
      }
      Button("About", systemImage: "info.circle") { ask(.about) }
    }
  }

  /// Offer what can be added to this place.
  private func addMenu(offersFolder: Bool) -> some View {
    Menu("Add", systemImage: "plus") {
      Button("Add File", systemImage: "waveform.badge.plus") { ask(.addFile) }
        .disabled(!canAddFile)
      if offersFolder {
        Button("New Folder", systemImage: "folder.badge.plus") { ask(.newFolder) }
      }
    }
  }

  /// Say how much a search has found, above the list of it.
  private func foundCount(of results: SearchResults) -> some View {
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Distance.rowLines))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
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

  /// Show `entry` as a row, in a band of its own while its Transcription is running,
  /// except while selecting, when only what is selected stands out.
  private func entryRow(
    for entry: Entry, nameRanges: [Range<String.Index>], folderName: String?,
    openingWords: String?
  ) -> some View {
    let isHighlighted = entry.id == highlighted || isSelected(.entry(entry.id))
    let isRunning = entry.state == .transcribing && !isSelecting
    return row(of: .entry(entry.id), opening: .entry(entry.id, openingWords: openingWords)) {
      EntryRow(
        entry: entry, nameRanges: nameRanges, folderName: folderName, now: now,
        isOnWash: isHighlighted || isRunning)
    }
    .onPage()
    // The end of the row is where its state is.
    .navigationLinkIndicatorVisibility(.hidden)
    .listRowBackground(
      EntryBackground(progress: isRunning ? entry.progress : nil, isHighlighted: isHighlighted)
    )
    .listRowSeparator(isRunning ? .hidden : .automatic)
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

extension View {
  /// Lay out a row of the plain list that lies on the page without a card.
  func onPage() -> some View {
    listRowInsets(
      EdgeInsets(
        top: Theme.Distance.rowPadding, leading: Theme.Distance.pageMargin,
        bottom: Theme.Distance.rowPadding, trailing: Theme.Distance.pageMargin)
    )
    .listRowSeparatorTint(Theme.line)
  }
}

/// Show one Folder in the list: its name, how many Entries it holds, and in words
/// whether any of them is running, waiting or needs attention.
private struct FolderRow: View {
  let folder: Folder

  /// Whether the row has a wash behind it, on which the usual ink is too faint.
  let isOnWash: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        // Beside the count, the name would be broken for want of width.
        VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
          FolderLabel(name: folder.name)
          count
          standing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: Theme.Distance.besideText) {
            FolderLabel(name: folder.name)
            Spacer(minLength: 0)
            standing
            count
          }
          // For a long name or much to say.
          HStack(spacing: Theme.Distance.besideText) {
            VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
              FolderLabel(name: folder.name)
              standing
            }
            Spacer(minLength: 0)
            count
          }
        }
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// What there is to say about the Entries inside, each part a text of its own.
  private var standing: some View {
    Group {
      if let text = folder.runningText {
        Text(text).foregroundStyle(Theme.violet)
      }
      if let text = folder.waitingText {
        Text(text).foregroundStyle(quiet)
      }
      if let text = folder.attentionText {
        Text(text).foregroundStyle(Theme.warning)
      }
    }
    .font(Theme.Style.state)
  }

  private var count: some View {
    Text(folder.countText)
      .foregroundStyle(quiet)
      .accessibilityLabel(folder.spokenCountText)
  }

  private var quiet: Color { isOnWash ? Theme.inkOnWash : Theme.ink2 }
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

/// Draw what is behind the row of an Entry: the page or, while its Transcription is
/// running, a band with a line along its foot that grows as it goes. Both are blue
/// for the Entry the person has just jumped to, and for one that is selected.
private struct EntryBackground: View {
  /// How far its Transcription is, or `nil` while it is not running.
  let progress: Double?

  let isHighlighted: Bool

  var body: some View {
    if let progress {
      (isHighlighted ? Theme.blueWash : Theme.violetWash)
        .overlay(alignment: .bottom) {
          GeometryReader { foot in
            Theme.violetFill
              .frame(width: foot.size.width * min(max(progress, 0), 1))
          }
          .frame(height: Theme.Distance.bandFoot)
        }
        .clipShape(.rect(cornerRadius: Theme.Corner.band))
        .padding(.horizontal, Theme.Distance.bandInset)
        .background(Theme.paper)
    } else {
      isHighlighted ? Theme.blueWash : Theme.paper
    }
  }
}

/// Show one Entry in the list: its name, the opening line of its Transcript if there is
/// one, and on the line below when it was added, how long it is and its Tags. At its
/// end is where its Transcription stands, unless it is finished. In a list from several
/// places the name of its Folder is below. One whose Transcript has the words of a
/// search is a `FoundEntryRow` instead.
private struct EntryRow: View {
  let entry: Entry

  /// Where a search found the words in its name.
  let nameRanges: [Range<String.Index>]

  /// The name of the Folder it is in, if that is to be shown.
  let folderName: String?

  /// The moment that decides whether it was added today.
  let now: Date

  /// Whether the row has a wash behind it, on which the usual inks are too faint.
  let isOnWash: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  /// Whether text is so large that what is side by side goes one below the other.
  private var isStacked: Bool { typeSize.isAccessibilitySize }

  var body: some View {
    sideBySide(spacing: Theme.Distance.besideText) {
      VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
        Text(AttributedString(entry.name, highlighting: nameRanges))
          .font(Theme.Style.entryName)
          .foregroundStyle(Theme.ink)
        if let line = entry.openingLine {
          Text(line)
            .font(Theme.Style.detail)
            .foregroundStyle(quiet)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The text is Hebrew, so it starts at the right edge whatever the language
            // of the interface around it.
            .environment(\.layoutDirection, .rightToLeft)
        }
        details
        if let folderName {
          Label(folderName, systemImage: "folder")
            .labelStyle(CloseLabelStyle())
            .font(Theme.Style.small)
            .foregroundStyle(quiet)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let text = entry.stateText {
        state(text)
      }
    }
    // Otherwise the line below a row with a labelled icon starts further in.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    .accessibilityElement(children: .combine)
  }

  /// What is known about the Entry, on one line. Its Tags come last, because they are
  /// what is cut off when it does not fit. Beside a state, which takes much of the width,
  /// they go below instead, and in the largest text they do always.
  private var details: some View {
    Group {
      if isStacked {
        VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
          added
          if !entry.tags.isEmpty { TagLine(tags: entry.tags, wraps: true) }
        }
      } else if entry.tags.isEmpty {
        added
      } else if entry.stateText == nil {
        addedAndTags
      } else {
        ViewThatFits(in: .horizontal) {
          addedAndTags
          VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
            added
            TagLine(tags: entry.tags)
          }
        }
      }
    }
    .font(Theme.Style.small)
    .foregroundStyle(quiet)
  }

  private var added: some View {
    Text(entry.addedText(now: now))
      .foregroundStyle(isOnWash ? Theme.inkOnWash : Theme.ink3)
      .lineLimit(isStacked ? nil : 1)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var addedAndTags: some View {
    HStack(spacing: Theme.Distance.besideIcon) {
      added
        .layoutPriority(1)
      Text(verbatim: "·")
        .accessibilityHidden(true)
      TagLine(tags: entry.tags)
    }
  }

  /// Show where the Transcription stands, which is `text`, beside its symbol.
  private func state(_ text: String) -> some View {
    HStack(spacing: Theme.Distance.besideIcon) {
      if let symbol = entry.state.symbol {
        Image(systemName: symbol)
          .accessibilityHidden(true)
      }
      // The violet band says that it is running, and the percentage is what changes.
      Text(entry.state == .transcribing ? entry.progressText : text)
        .lineLimit(isStacked ? nil : 1)
        .accessibilityLabel(text)
    }
    .font(Theme.Style.state)
    .foregroundStyle(entry.state.color ?? quiet)
    .layoutPriority(1)
  }

  /// Lay out `content` in a line, or at the largest text sizes in a column.
  private func sideBySide(
    spacing: CGFloat, @ViewBuilder content: () -> some View
  ) -> some View {
    let layout =
      isStacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Distance.rowLines))
      : AnyLayout(HStackLayout(spacing: spacing))
    return layout { content() }
  }

  /// The colour of what is said about the Entry below its name.
  private var quiet: Color { isOnWash ? Theme.inkOnWash : Theme.ink2 }
}

extension Entry.State {
  /// The symbol beside the words for this state, or `nil` for a finished Entry, which
  /// has neither.
  var symbol: String? {
    switch self {
    case .waiting: "clock"
    case .transcribing: "waveform"
    case .finished: nil
    case .failed: "exclamationmark.octagon"
    case .cancelled: "xmark.circle"
    case .interrupted: "exclamationmark.triangle"
    }
  }

  /// The colour of both, or `nil` for a state that is nothing to look at.
  var color: Color? {
    switch self {
    case .waiting, .finished: nil
    case .transcribing: Theme.violet
    case .failed, .cancelled, .interrupted: Theme.warning
    }
  }
}
