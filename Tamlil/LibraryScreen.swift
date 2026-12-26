import SwiftUI
import TamlilCore
import TamlilEngine
import UniformTypeIdentifiers

/// Show the Library, place by place, and let a person add a Recording to it from
/// Files, choosing the options for its Transcription first, sort it into
/// Folders, put Tags on Entries and list those that share them, search a place, or
/// rename or delete an Entry, a Folder or a Tag.
struct LibraryScreen: View {
  /// Something the person has to be told about a file they added, about Entries
  /// and Folders they wanted to delete or move, or about a Tag they wanted to
  /// change.
  private struct Notice: Identifiable {
    let id = UUID()

    /// The name of the file or, if there is none, of the Entry, Folder or Tag.
    /// It is empty when several things are concerned.
    let name: String

    let reason: Reason
  }

  /// Why nothing was saved of a file the person added, or something was not
  /// deleted, moved or changed.
  private enum Reason {
    /// This Entry already holds the file.
    case alreadySaved(Entry.ID)
    case notAdded(AdditionFailure)
    /// This Entry could not be deleted.
    case notDeleted(Entry.ID)
    case folderNotDeleted(FolderFailure)
    /// One Entry or Folder stayed where it was.
    case notMoved(FolderFailure)
    /// Several stayed where they were, or some of them did.
    case notAllMoved(FolderFailure)
    /// A Tag may still have its old name, or still be, on some Entries.
    case tagNotRenamed
    case tagNotRemoved

    /// The Entry it is about, without which there is nothing left to say.
    var entry: Entry.ID? {
      switch self {
      case .alreadySaved(let id), .notDeleted(let id): id
      case .notAdded, .folderNotDeleted, .notMoved, .notAllMoved, .tagNotRenamed,
        .tagNotRemoved:
        nil
      }
    }

    /// Whether it tells how sorting into Folders went, which the next change to
    /// them makes old news.
    var isAboutFolders: Bool {
      switch self {
      case .folderNotDeleted, .notMoved, .notAllMoved: true
      case .alreadySaved, .notAdded, .notDeleted, .tagNotRenamed, .tagNotRemoved: false
      }
    }

    /// Whether it tells how changing a Tag went, which the next change to one makes
    /// old news.
    var isAboutTags: Bool {
      switch self {
      case .tagNotRenamed, .tagNotRemoved: true
      default: false
      }
    }
  }

  /// What the person is giving a name in the dialog, as it was when that opened.
  private enum Naming {
    case entry(Entry)
    case folder(Folder)
    /// A Folder that is yet to be made in this place.
    case newFolder(in: Folder.ID?)
    case tag(Tag)

    var title: String {
      switch self {
      case .entry, .folder, .tag: "Rename"
      case .newFolder: "New Folder"
      }
    }

    var currentName: String {
      switch self {
      case .entry(let entry): entry.name
      case .folder(let folder): folder.name
      case .newFolder: ""
      case .tag(let tag): tag.name
      }
    }
  }

  /// What the person is asked about deleting, as it was when they were.
  private enum DeletionCandidate {
    case entry(Entry)
    case folder(Folder)
    /// A Tag, which goes from every Entry and takes none with it.
    case tag(Tag)

    var name: String {
      switch self {
      case .entry(let entry): entry.name
      case .folder(let folder): folder.name
      case .tag(let tag): tag.name
      }
    }
  }

  /// Two Tags the person is asked about making one, by giving `tag` the name of
  /// `other`.
  private struct Joining {
    let tag: Tag
    let other: Tag
  }

  /// The Entries the person is putting Tags on or taking them off.
  private struct Tagging: Identifiable {
    let id = UUID()
    let entries: Set<Entry.ID>
  }

  /// What the person is choosing a new place for.
  private struct Moving {
    let contents: Set<LibraryContent>

    /// The places they are in.
    let origins: Set<Folder.ID?>
  }

  let library: Library<SpeechModel>
  let player: Player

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

  /// Set to an Entry to open its screen above whatever is open here, for the
  /// person who asks for what is playing. It is set back to `nil` at once.
  @Binding var entryToOpen: Entry.ID?

  /// Kept up to the Entry whose screen is in view, unless this whole screen is
  /// covered.
  @Binding var shownEntry: Entry.ID?

  /// Called when the person goes on to add a file.
  let onAddFile: () -> Void

  @State private var isChoosing = false

  /// The place that was open when the person last went to add a file.
  @State private var placeToAdd: Folder.ID?

  /// The picked file being looked up in the Library, until it is known whether
  /// it is there already.
  @State private var checking: PickedRecording?

  /// The picked file whose options the person is to choose.
  @State private var chosen: PickedRecording?

  /// How many files are being copied into the Library.
  @State private var additionsUnderway = 0

  @State private var notices: [Notice] = []

  @State private var isNaming = false

  /// What the person was last asked to name.
  @State private var naming: Naming?

  /// The name as edited in the dialog.
  @State private var newName = ""

  /// Why the name in the dialog could not be given, if it was tried.
  @State private var nameRefusal: FolderFailure?

  /// Whether the person is asked for another name, after one was refused.
  ///
  /// A dialog closes on every answer, and SwiftUI does not open one again while
  /// it is closing. So there are two alike, which take turns.
  @State private var isNamingAgain = false

  /// The Folders that are open, one inside the other, and the Entry that is, if
  /// any.
  @State private var path: [OpenPage] = []

  /// What is typed in the search field of the open place.
  @State private var typed = ""

  /// Whether that search field is in use.
  @State private var isSearchPresented = false

  @State private var isSelecting = false
  @State private var selection: Set<LibraryContent> = []

  @State private var moving: Moving?

  /// The Folders the person has opened to find a new place.
  @State private var movePath: [Folder.ID] = []

  /// The Tags that are picked on the main page. They are dropped before a Folder
  /// can be opened.
  @State private var picked: Set<Tag.ID> = []

  @State private var tagging: Tagging?

  @State private var isConfirmingJoining = false

  /// What the person was last asked about joining, which outlasts the question as
  /// `deletionCandidate` does.
  @State private var joining: Joining?

  @State private var isConfirmingDeletion = false

  /// What the person was last asked about deleting. It outlasts the question,
  /// which would otherwise lose its name while it disappears.
  @State private var deletionCandidate: DeletionCandidate?

  /// The Folder that is open, perhaps below an Entry, or `nil` on the main page.
  private var openPlace: Folder.ID? {
    path.compactMap { page in
      if case .folder(let id) = page { id } else { nil }
    }.last
  }

  /// The picked file whose options are on screen. One that was looked up while
  /// the person had a dialog open, or was moving or tagging something, waits for
  /// them to be done, so that a name they are typing is not lost.
  private var offered: PickedRecording? {
    let isBusy =
      isNaming || isNamingAgain || isConfirmingDeletion || isConfirmingJoining || moving != nil
      || tagging != nil
    return isBusy ? nil : chosen
  }

  /// Whether the options or another screen lie above the list, where a dialog
  /// about what is in it would have no place. A menu opened before that may
  /// still ask for one.
  private var isListHidden: Bool { isCovered || offered != nil || moving != nil }

  /// The Entry whose screen is on top here, if one is.
  private var topEntry: Entry.ID? {
    guard offered == nil, moving == nil, case .entry(let id, _) = path.last else { return nil }
    return id
  }

  var body: some View {
    NavigationStack(path: $path) {
      placeScreen(for: nil)
        .navigationDestination(for: OpenPage.self) { page in
          switch page {
          case .folder(let id): placeScreen(for: id)
          case .entry(let id, let openingWords):
            EntryScreen(
              library: library, player: player, id: id, openingWords: openingWords,
              onRename: { startNaming(.entry($0)) }, onTag: { startTagging([id]) })
          }
        }
    }
    .onChange(of: typed) {
      library.search(for: typed, in: openPlace, with: picked)
      if library.isSearching { isSelecting = false }
    }
    .onChange(of: picked) { library.search(for: typed, in: openPlace, with: picked) }
    // A search is of the place it was started in.
    .onChange(of: openPlace) { endSearch() }
    .accessibilityHidden(offered != nil || moving != nil)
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
      } else if let moving {
        MoveScreen(
          library: library, contents: moving.contents, origins: moving.origins, path: $movePath,
          makeFolder: { askForName(of: .newFolder(in: $0)) },
          move: { move(moving, to: $0) },
          cancel: { self.moving = nil }
        )
        .background(.background)
      }
    }
    .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.mpeg4Audio, .mp3, .wav]) {
      result in
      guard case .success(let recording) = result else { return }
      let picked = PickedRecording(recording, for: placeToAdd)
      checking = picked
      Task { await check(picked) }
    }
    .modifier(nameDialog(isPresented: $isNaming, next: $isNamingAgain))
    .modifier(nameDialog(isPresented: $isNamingAgain, next: $isNaming))
    .alert(deletionQuestion, isPresented: $isConfirmingDeletion, presenting: deletionCandidate) {
      candidate in
      switch candidate {
      case .entry(let entry):
        Button("Delete", role: .destructive) { delete(entry) }
      case .folder(let folder) where folder.isEmpty:
        Button("Delete", role: .destructive) { delete(folder, withContents: false) }
      case .folder(let folder):
        let contents = folder.entryCount > 0 ? "Recordings" : "Folders"
        Button("Keep \(contents)") { delete(folder, withContents: false) }
        Button("Delete \(contents)", role: .destructive) { delete(folder, withContents: true) }
      case .tag(let tag):
        Button("Remove", role: .destructive) { remove(tag) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { candidate in
      Text(deletionExplanation(for: candidate))
    }
    .alert("Join Tags?", isPresented: $isConfirmingJoining, presenting: joining) { joining in
      Button("Join") { rename(joining.tag, to: joining.other.name, joining: true) }
      Button("Cancel", role: .cancel) {}
    } message: { joining in
      Text(
        "There is already a tag “\(joining.other.name)”. “\(joining.tag.name)” will become one "
          + "with it. This can't be undone.")
    }
    // Selecting ends with it, since what is selected may have left the list with
    // the Tags it had.
    .sheet(item: $tagging, onDismiss: { withAnimation { isSelecting = false } }) { tagging in
      TagsSheet(library: library, entries: tagging.entries) { self.tagging = nil }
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
      isNaming = false
      isNamingAgain = false
      isConfirmingDeletion = false
      isConfirmingJoining = false
      moving = nil
      tagging = nil
    }
    .onChange(of: library.tags.map(\.id)) { _, remaining in
      picked.formIntersection(remaining)
    }
    .onChange(of: library.entries.map(\.id)) { former, remaining in
      // A new Entry has no Tags, and would be missing from the list.
      if !picked.isEmpty, !Set(remaining).isSubset(of: former) {
        picked = []
        // What is selected may be in Folders, out of sight from then on.
        isSelecting = false
      }
      // Nothing may lead to an Entry that was deleted, or go on showing it.
      path.removeAll { page in
        if case .entry(let id, _) = page { !remaining.contains(id) } else { false }
      }
      selection = selection.filter { content in
        if case .entry(let id) = content { remaining.contains(id) } else { true }
      }
      notices.removeAll { notice in
        notice.reason.entry.map { !remaining.contains($0) } ?? false
      }
      if case .entry(let entry) = naming, !remaining.contains(entry.id) {
        isNaming = false
        isNamingAgain = false
      }
      // A file may have been added to the Folder since the person was told how
      // many Entries they would delete with it.
      if case .folder(let folder) = deletionCandidate,
        library.folder(folder.id)?.entryCount != folder.entryCount
      {
        isConfirmingDeletion = false
      }
    }
    .onChange(of: path) { isSelecting = false }
    .onChange(of: topEntry, initial: true) { shownEntry = topEntry }
    .onChange(of: entryToOpen) {
      guard let entry = entryToOpen else { return }
      entryToOpen = nil
      // Both would stay above it. As when a Recording is shared, nothing changes.
      chosen = nil
      moving = nil
      open(entry)
    }
    .onChange(of: highlighted) {
      // The Entry is shown in the list of the place it is in, which may not be
      // open, or be covered by another Entry, or be left out by a search or for
      // want of the picked Tags.
      guard let highlighted else { return }
      endSearch()
      picked = []
      isSelecting = false
      path = library.path(to: highlighted).map { .folder($0) }
    }
    .task(id: highlighted) {
      guard highlighted != nil else { return }
      // Cancelled when another Entry is highlighted, which then has its own
      // two seconds.
      guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      withAnimation { highlighted = nil }
    }
  }

  /// List what is in `place`.
  private func placeScreen(for place: Folder.ID?) -> some View {
    PlaceScreen(
      library: library, place: place, isHidden: isListHidden, highlighted: highlighted,
      results: place == openPlace ? library.searchResults : nil,
      typed: whileOpen(place, $typed, otherwise: ""),
      isSearchPresented: whileOpen(place, $isSearchPresented, otherwise: false),
      isSelecting: $isSelecting, selection: $selection,
      picked: whileOpen(place, $picked, otherwise: []), ask: { handle($0, in: place) }
    ) {
      if library.searchResults == nil || hasNews { controls(for: place) }
    }
  }

  /// Give the screen of `place` its hold on `state`, which all of them share,
  /// only while it is the one that is open.
  private func whileOpen<Value>(
    _ place: Folder.ID?, _ state: Binding<Value>, otherwise value: Value
  ) -> Binding<Value> {
    Binding {
      place == openPlace ? state.wrappedValue : value
    } set: {
      if place == openPlace { state.wrappedValue = $0 }
    }
  }

  private func endSearch() {
    typed = ""
    isSearchPresented = false
  }

  /// Whether there is anything to say about what the person did before, or about
  /// files being added. During a search nothing else is shown below the list,
  /// which leaves the room to what was found.
  private var hasNews: Bool {
    !notices.isEmpty || checking != nil || additionsUnderway > 0
  }

  /// Offer **Add File**, or **Move** and **Tags** while the person selects, unless
  /// a search is on, below whatever there is to say about what they did before.
  private func controls(for place: Folder.ID?) -> some View {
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
      if isSelecting {
        HStack(spacing: 24) {
          Button("Move") { startMoving(selection, from: place) }
            .disabled(selection.isEmpty)
          // Not for a Folder, which cannot have any.
          Button("Tags") { startTagging(selectedEntries ?? []) }
            .disabled(selectedEntries == nil)
        }
        .buttonStyle(.borderedProminent)
      } else if !library.isSearching {
        Button("Add File") {
          notices = []
          onAddFile()
          placeToAdd = place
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

  private func entry(_ id: Entry.ID) -> Entry? { library.entries.first { $0.id == id } }

  /// Open the screen of the Entry `id`, or go back to it if it is open below
  /// another, so that going back from it leads to where the person was.
  private func open(_ id: Entry.ID) {
    let index = path.lastIndex { page in
      if case .entry(id, _) = page { true } else { false }
    }
    if let index {
      path.removeSubrange((index + 1)...)
    } else {
      path.append(.entry(id, openingWords: nil))
    }
  }

  /// Go on to what the person asked for in the list of `place`.
  private func handle(_ request: LibraryRequest, in place: Folder.ID?) {
    switch request {
    case .newFolder: startNaming(.newFolder(in: place))
    // Each is looked up, since it may have changed after the menu was opened.
    case .rename(.folder(let id)):
      if let folder = library.folder(id) { startNaming(.folder(folder)) }
    case .rename(.entry(let id)):
      if let entry = entry(id) { startNaming(.entry(entry)) }
    case .delete(.folder(let id)):
      if let folder = library.folder(id) { confirmDeletion(of: .folder(folder)) }
    case .delete(.entry(let id)):
      if let entry = entry(id) { confirmDeletion(of: .entry(entry)) }
    case .move(let content): startMoving([content], from: place)
    case .tag(let id): startTagging([id])
    case .renameTag(let tag): startNaming(.tag(tag))
    case .removeTag(let tag): confirmDeletion(of: .tag(tag))
    }
  }

  /// The selected Entries, or `nil` if there are none or a Folder is selected too.
  private var selectedEntries: Set<Entry.ID>? {
    let entries = selection.compactMap { content in
      if case .entry(let id) = content { id } else { nil }
    }
    return entries.isEmpty || entries.count < selection.count ? nil : Set(entries)
  }

  /// Let the person put Tags on `entries` or take them off.
  private func startTagging(_ entries: Set<Entry.ID>) {
    guard !isListHidden else { return }
    tagging = Tagging(entries: entries)
  }

  /// Give `tag` the name `name` everywhere, or ask first if there is a Tag of that
  /// name to join it with.
  private func rename(_ tag: Tag, to name: String, joining isAgreed: Bool = false) {
    notices.removeAll { $0.reason.isAboutTags }
    do throws(TagFailure) {
      let renamed = try library.renameTag(tag.id, to: name, joining: isAgreed)
      if picked.remove(tag.id) != nil, let renamed { picked.insert(renamed.id) }
    } catch {
      switch error {
      case .nameTaken(let other):
        joining = Joining(tag: tag, other: other)
        isConfirmingJoining = true
      case .notWritten: notices.append(Notice(name: tag.name, reason: .tagNotRenamed))
      // The dialog does not let a blank name through.
      case .blankName: break
      }
    }
  }

  /// Take `tag` off every Entry, and say so if it could not be done.
  private func remove(_ tag: Tag) {
    notices.removeAll { $0.reason.isAboutTags }
    do {
      try withAnimation { try library.removeTag(tag.id) }
    } catch {
      notices.append(Notice(name: tag.name, reason: .tagNotRemoved))
    }
  }

  /// The title of the question asked before something is deleted.
  private var deletionQuestion: String {
    let verb = if case .tag = deletionCandidate { "Remove" } else { "Delete" }
    return "\(verb) “\(deletionCandidate?.name ?? "")”?"
  }

  /// Say what deleting `candidate` would do.
  private func deletionExplanation(for candidate: DeletionCandidate) -> String {
    switch candidate {
    case .entry:
      "Its audio and transcript will be removed from Tamlil. This can't be undone."
    case .folder(let folder) where folder.isEmpty:
      "The folder is empty."
    case .folder(let folder) where folder.entryCount == 0:
      "It holds no recordings, only other folders. If you keep them, they move up one level."
    case .folder(let folder):
      "It holds \(folder.recordingCountText). If you keep what is in it, that moves up one level. "
        + "If you delete it, the audio and transcripts are removed from Tamlil, which can't be "
        + "undone."
    case .tag(let tag):
      "It will be taken off \(recordingCountText(library.entries(with: [tag.id]).count)). No "
        + "recording is deleted."
    }
  }

  private func confirmDeletion(of candidate: DeletionCandidate) {
    guard !isListHidden else { return }
    deletionCandidate = candidate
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

  /// Delete `folder`, moving what is in it up one level unless that is to be
  /// deleted too, and say so if it could not be done.
  private func delete(_ folder: Folder, withContents: Bool) {
    notices.removeAll { $0.reason.isAboutFolders }
    let failure: FolderFailure? = withAnimation {
      do throws(FolderFailure) {
        if withContents {
          try library.deleteFolderWithContents(folder.id)
        } else {
          try library.deleteFolderKeepingContents(folder.id)
        }
        return nil
      } catch {
        return error
      }
    }
    if let failure {
      notices.append(Notice(name: folder.name, reason: .folderNotDeleted(failure)))
    }
  }

  /// Let the person choose a new place for `contents`, which are listed in `place`.
  private func startMoving(_ contents: Set<LibraryContent>, from place: Folder.ID?) {
    guard !isListHidden else { return }
    // An Entry that has a picked Tag, or that a search found, may be anywhere.
    let origins = contents.map { content in
      if case .entry(let id) = content { library.path(to: id).last } else { place }
    }
    movePath = []
    moving = Moving(contents: contents, origins: Set(origins))
  }

  /// Put what the person is moving in `place`, and say so if any of it could not
  /// be.
  private func move(_ moving: Moving, to place: Folder.ID?) {
    var entries: Set<Entry.ID> = []
    var folders: Set<Folder.ID> = []
    for content in moving.contents {
      switch content {
      case .entry(let id): entries.insert(id)
      case .folder(let id): folders.insert(id)
      }
    }
    // Asked for now, while each is where it was.
    let name = moving.contents.count == 1 ? moving.contents.first.flatMap(name(of:)) : nil
    self.moving = nil
    isSelecting = false
    notices.removeAll { $0.reason.isAboutFolders }
    do throws(FolderFailure) {
      try library.move(entries: entries, folders: folders, to: place)
    } catch {
      notices.append(
        Notice(name: name ?? "", reason: name == nil ? .notAllMoved(error) : .notMoved(error)))
    }
  }

  private func name(of content: LibraryContent) -> String? {
    switch content {
    case .entry(let id): entry(id)?.name
    case .folder(let id): library.folder(id)?.name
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
    case .folderNotDeleted(.notWritten):
      return "“\(notice.name)” couldn't be deleted. What is left of it is still there."
    case .folderNotDeleted(let failure):
      let explanation = "“\(notice.name)” wasn't deleted. \(failure.message)"
      guard case .namesTaken(let names) = failure else { return explanation }
      return explanation
        + (names.count == 1 ? " Rename one of the two first." : " Rename one of each two first.")
    case .notMoved(let failure):
      return "“\(notice.name)” wasn't moved. \(failure.message)"
    case .notAllMoved(.notWritten):
      return "Not everything was moved. \(FolderFailure.notWritten.message)"
    case .notAllMoved(let failure):
      return "Nothing was moved. \(failure.message)"
    case .tagNotRenamed:
      return "“\(notice.name)” wasn't renamed on every recording. Check that there is enough "
        + "free space, then rename it again."
    case .tagNotRemoved:
      return "“\(notice.name)” wasn't removed from every recording. Check that there is enough "
        + "free space, then remove it again."
    }
  }

  /// Ask for a name for `naming`, if the list it is in can be seen.
  private func startNaming(_ naming: Naming) {
    guard !isListHidden else { return }
    askForName(of: naming)
  }

  /// Open the dialog that names `naming`, with its present name filled in.
  private func askForName(of naming: Naming) {
    switch naming {
    case .entry: renameFailure = nil
    case .folder, .newFolder: notices.removeAll { $0.reason.isAboutFolders }
    case .tag: notices.removeAll { $0.reason.isAboutTags }
    }
    self.naming = naming
    newName = naming.currentName
    nameRefusal = nil
    isNaming = true
  }

  /// Make the dialog that names what `naming` says, open while `isPresented` is
  /// true. If the name is refused, the one behind `next` takes over.
  private func nameDialog(isPresented: Binding<Bool>, next: Binding<Bool>) -> NameDialog {
    NameDialog(
      title: naming?.title ?? "", isPresented: isPresented, name: $newName,
      refusal: nameRefusal?.message
    ) {
      guard let naming else { return }
      next.wrappedValue = !saveName(of: naming)
    }
  }

  /// Give `naming` the name in the dialog, and return false if a Folder cannot
  /// have it, for the person to be asked again.
  private func saveName(of naming: Naming) -> Bool {
    do throws(FolderFailure) {
      switch naming {
      case .entry(let entry):
        guard !library.rename(entry.id, to: newName) else { return true }
        renameFailure = "“\(entry.name)” wasn't renamed. Check that there is enough free space."
      case .folder(let folder):
        try library.renameFolder(folder.id, to: newName)
      case .newFolder(let place):
        let made = try library.makeFolder(named: newName, in: place)
        // Made on the way to moving something, it is most likely the place.
        if moving != nil { movePath.append(made) }
      case .tag(let tag): rename(tag, to: newName)
      }
      return true
    } catch {
      nameRefusal = error
      return false
    }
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

    switch await library.add(picked.file, to: picked.place, options: options) {
    case .added:
      break
    case .alreadySaved(let entry):
      notices.append(Notice(name: picked.name, reason: .alreadySaved(entry.id)))
    case .failed(let failure):
      notices.append(Notice(name: picked.name, reason: .notAdded(failure)))
    }
  }
}

/// Ask for a name, saying why the last one was refused if it was.
private struct NameDialog: ViewModifier {
  let title: String
  @Binding var isPresented: Bool
  @Binding var name: String
  let refusal: String?
  let save: () -> Void

  func body(content: Content) -> some View {
    content.alert(title, isPresented: $isPresented) {
      TextField("Name", text: $name)
      Button("Cancel", role: .cancel) {}
      Button("Save", action: save)
        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    } message: {
      if let refusal { Text(refusal) }
    }
  }
}
