import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit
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
    /// Several things were to be deleted, and some of them or all are still there.
    case notAllDeleted(FolderFailure)
    /// A Tag may still have its old name, or still be, on some Entries.
    case tagNotRenamed
    case tagNotRemoved

    /// The Entry it is about, without which there is nothing left to say.
    var entry: Entry.ID? {
      switch self {
      case .alreadySaved(let id), .notDeleted(let id): id
      case .notAdded, .folderNotDeleted, .notMoved, .notAllMoved, .notAllDeleted,
        .tagNotRenamed, .tagNotRemoved:
        nil
      }
    }

    /// Whether it tells how sorting into Folders went, which the next change to
    /// them makes old news.
    var isAboutFolders: Bool {
      switch self {
      case .folderNotDeleted, .notMoved, .notAllMoved, .notAllDeleted: true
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
    /// Several things at once, and what that comes to.
    case several(Set<LibraryContent>, Deletion)

    var question: String {
      switch self {
      case .entry(let entry): "Delete \(quoted(entry.name))?"
      case .folder(let folder): "Delete \(quoted(folder.name))?"
      case .tag(let tag): "Remove \(quoted(tag.name))?"
      case .several(_, let deletion): deletion.question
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
  private struct Moving: Identifiable {
    let id = UUID()
    let contents: Set<LibraryContent>

    /// The places they are in.
    let origins: Set<Folder.ID?>
  }

  /// A picked file whose options the person is choosing, or that turned out to be in the
  /// Library already.
  private struct Offer: Identifiable {
    let id = UUID()
    let picked: PickedRecording
    let file: ExaminedFile
  }

  let library: Library<SpeechModel>
  let player: Player

  /// The speech model, without which nothing starts.
  let loader: ModelLoader<Transcriber<SpeechModel>>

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

  /// Called when the person goes on to add a file.
  let onAddFile: () -> Void

  @State private var isChoosing = false

  /// The place that was open when the person last went to add a file.
  @State private var placeToAdd: Folder.ID?

  /// The picked file being looked at, until its sheet can be shown.
  @State private var checking: PickedRecording?

  /// The picked file whose sheet is on screen. Only `check(_:)` sets it, once nothing
  /// else is.
  @State private var offered: Offer?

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

  /// Whether the files picker or anything else of this screen's is open above the list.
  /// It is no longer once that begins to close.
  private var isPresenting: Bool {
    isChoosing || isNaming || isNamingAgain || isConfirmingDeletion || isConfirmingJoining
      || moving != nil || tagging != nil
  }

  /// Whether the sheet of a picked file or another screen lies above the list, where a dialog
  /// about what is in it would have no place. A menu opened before that may
  /// still ask for one.
  private var isListHidden: Bool { isCovered || offered != nil }

  var body: some View {
    NavigationStack(path: $path) {
      placeScreen(for: nil)
        .navigationDestination(for: OpenPage.self) { page in
          switch page {
          case .folder(let id): placeScreen(for: id)
          case .entry(let id, let openingWords, let summaryWords):
            EntryScreen(
              library: library, player: player, id: id, openingWords: openingWords,
              summaryWords: summaryWords,
              onRename: { startNaming(.entry($0)) }, onTag: { startTagging([id]) })
          case .about: AboutScreen(loader: loader)
          case .guide(let guide): GuideScreen(guide: guide)
          }
        }
    }
    .announcing(shownNotices)
    .onChange(of: typed) {
      library.search(for: typed, in: openPlace, with: picked)
      if library.isSearching { isSelecting = false }
    }
    .onChange(of: picked) { library.search(for: typed, in: openPlace, with: picked) }
    // A search is of the place it was started in.
    .onChange(of: openPlace) { endSearch() }
    .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.mpeg4Audio, .mp3, .wav]) {
      result in
      guard case .success(let recording) = result else { return }
      let picked = PickedRecording(recording, for: placeToAdd)
      checking = picked
      Task { await check(picked) }
    }
    .modifier(nameDialog(isPresented: $isNaming, next: $isNamingAgain))
    .modifier(nameDialog(isPresented: $isNamingAgain, next: $isNaming))
    .alert(
      deletionCandidate?.question ?? "", isPresented: $isConfirmingDeletion,
      presenting: deletionCandidate
    ) { candidate in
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
      case .several(let contents, let deletion):
        if deletion.offersToKeep {
          Button(deletion.keepText) { delete(contents, keepingContents: true) }
        }
        Button(deletion.deleteText, role: .destructive) {
          delete(contents, keepingContents: false)
        }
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
        "There is already a tag \(quoted(joining.other.name)). \(quoted(joining.tag.name)) will "
          + "become one with it. This can't be undone.")
    }
    // Selecting ends with it, since what is selected may have left the list with
    // the Tags it had.
    .sheet(item: $tagging, onDismiss: { withSystemAnimation { isSelecting = false } }) { tagging in
      TagsSheet(library: library, entries: tagging.entries) { self.tagging = nil }
    }
    .sheet(item: $offered) { offer in
      NewRecordingSheet(
        library: library, picked: offer.picked, file: offer.file,
        start: { start(offer, options: $0) },
        jump: { jump(to: $0, from: offer) },
        cancel: { offered = nil }
      )
    }
    .sheet(item: $moving) { moving in
      MoveScreen(
        library: library, contents: moving.contents, origins: moving.origins,
        move: { move(moving, to: $0) },
        cancel: { self.moving = nil }
      )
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
      offered = nil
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
      if case .several(let contents, let deletion) = deletionCandidate,
        library.deletion(entries: contents.entries, folders: contents.folders) != deletion
      {
        isConfirmingDeletion = false
      }
    }
    .onChange(of: path) { isSelecting = false }
    .onChange(of: entryToOpen) {
      guard let entry = entryToOpen else { return }
      entryToOpen = nil
      // These would stay above it. As when a Recording is shared, nothing changes.
      offered = nil
      moving = nil
      tagging = nil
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
      withSystemAnimation { highlighted = nil }
    }
  }

  /// List what is in `place`.
  private func placeScreen(for place: Folder.ID?) -> some View {
    PlaceScreen(
      library: library, place: place, notices: shownNotices, isHidden: isCovered,
      highlighted: highlighted,
      results: place == openPlace ? library.searchResults : nil,
      typed: whileOpen(place, $typed, otherwise: ""),
      isSearchPresented: whileOpen(place, $isSearchPresented, otherwise: false),
      isSelecting: $isSelecting, selection: $selection,
      picked: whileOpen(place, $picked, otherwise: []), canAddFile: checking == nil,
      ask: { handle($0, in: place) }
    ) {
      if hasNews || isFirstSearchUnderway { news }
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

  /// Whether files are being added.
  private var hasNews: Bool { checking != nil || additionsUnderway > 0 }

  /// What there is to say at the top of the list: how things went that the person
  /// did before, and why nothing starts while the speech model is not there.
  private var shownNotices: [NoticeContent] {
    var shown = notices.map { notice in
      NoticeContent(
        id: notice.id.uuidString, text: text(of: notice), action: action(for: notice),
        dismiss: { dismiss(notice) })
    }
    if let text = loader.status.notice {
      let kind: NoticeContent.Kind = loader.status == .failed ? .problem : .underway
      shown.append(NoticeContent(id: "model: \(text)", text: text, kind: kind))
    }
    return shown
  }

  /// Offer to show the Entry that already holds the file `notice` is about, if it is
  /// about one.
  private func action(for notice: Notice) -> NoticeContent.Action? {
    guard case .alreadySaved(let existing) = notice.reason else { return nil }
    return NoticeContent.Action(title: "Jump to Entry") {
      dismiss(notice)
      highlighted = existing
    }
  }

  /// Whether a search is on that has found nothing yet, not even for the words before.
  private var isFirstSearchUnderway: Bool {
    library.isSearching && library.searchResults == nil
  }

  /// Say what is going on that the person has to wait for: a file being added, or a
  /// search.
  private var news: some View {
    VStack(spacing: Theme.Distance.besideText) {
      if checking != nil {
        ProgressView("Checking…")
          .inks()
      } else if additionsUnderway > 0 {
        ProgressView("Adding…")
          .inks()
      }
      if isFirstSearchUnderway {
        ProgressView("Searching…")
          .inks()
      }
    }
    .frame(maxWidth: .infinity)
    .padding(Theme.Distance.inset)
    .background(Theme.paper)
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
    case .about:
      // The menu may have been opened before another screen covered the list.
      if !isListHidden { path.append(.about) }
    case .addFile: chooseFile(for: place)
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
    case .moveSelection: startMoving(selection, from: place)
    case .tagSelection: startTagging(selection.entries)
    case .deleteSelection:
      // One thing alone is asked about by its name.
      if selection.count == 1, let only = selection.first {
        handle(.delete(only), in: place)
      } else {
        let deletion = library.deletion(entries: selection.entries, folders: selection.folders)
        confirmDeletion(of: .several(selection, deletion))
      }
    }
  }

  /// Let the person pick a Recording from Files to add to `place`.
  private func chooseFile(for place: Folder.ID?) {
    guard !isListHidden, checking == nil else { return }
    notices = []
    onAddFile()
    placeToAdd = place
    isChoosing = true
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
      try withSystemAnimation { try library.removeTag(tag.id) }
    } catch {
      notices.append(Notice(name: tag.name, reason: .tagNotRemoved))
    }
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
    case .several(_, let deletion):
      deletion.explanation
    }
  }

  private func confirmDeletion(of candidate: DeletionCandidate) {
    guard !isListHidden else { return }
    deletionCandidate = candidate
    isConfirmingDeletion = true
  }

  /// Delete `entry` from the Library, and say so if it could not be. Selecting ends
  /// with it, if that is how it was chosen.
  private func delete(_ entry: Entry) {
    do {
      try withSystemAnimation {
        isSelecting = false
        try library.delete(entry.id)
      }
    } catch {
      notices.append(Notice(name: entry.name, reason: .notDeleted(entry.id)))
    }
  }

  /// Delete `folder`, moving what is in it up one level unless that is to be
  /// deleted too, and say so if it could not be done.
  private func delete(_ folder: Folder, withContents: Bool) {
    if let failure = failureToDelete([.folder(folder.id)], keepingContents: !withContents) {
      notices.append(Notice(name: folder.name, reason: .folderNotDeleted(failure)))
    }
  }

  /// Delete everything in `contents`, moving what is in its Folders up one level if that
  /// is to be kept, and say so if it could not all be done.
  private func delete(_ contents: Set<LibraryContent>, keepingContents: Bool) {
    if let failure = failureToDelete(contents, keepingContents: keepingContents) {
      notices.append(Notice(name: "", reason: .notAllDeleted(failure)))
    }
  }

  /// Delete everything in `contents`, end selecting, and return why it was not all done,
  /// if it was not.
  private func failureToDelete(
    _ contents: Set<LibraryContent>, keepingContents: Bool
  ) -> FolderFailure? {
    notices.removeAll { $0.reason.isAboutFolders }
    let failure: FolderFailure? = withSystemAnimation {
      isSelecting = false
      do throws(FolderFailure) {
        try library.delete(
          entries: contents.entries, folders: contents.folders, keepingContents: keepingContents)
        return nil
      } catch {
        return error
      }
    }
    return failure
  }

  /// Let the person choose a new place for `contents`, which are listed in `place`.
  private func startMoving(_ contents: Set<LibraryContent>, from place: Folder.ID?) {
    guard !isListHidden else { return }
    // An Entry that has a picked Tag, or that a search found, may be anywhere.
    let origins = contents.map { content in
      if case .entry(let id) = content { library.path(to: id).last } else { place }
    }
    moving = Moving(contents: contents, origins: Set(origins))
  }

  /// Put what the person is moving in `place`, and say so if any of it could not
  /// be.
  private func move(_ moving: Moving, to place: Folder.ID?) {
    // Asked for now, while each is where it was.
    let name = moving.contents.count == 1 ? moving.contents.first.flatMap(name(of:)) : nil
    self.moving = nil
    isSelecting = false
    notices.removeAll { $0.reason.isAboutFolders }
    do throws(FolderFailure) {
      try library.move(
        entries: moving.contents.entries, folders: moving.contents.folders, to: place)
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
      return alreadySavedText(notice.name, as: entryName)
    case .notAdded(let failure):
      return "\(quoted(notice.name)) wasn't added. \(failure.message)"
    case .notDeleted:
      return "\(quoted(entryName)) couldn't be deleted."
    case .folderNotDeleted(.notWritten):
      return "\(quoted(notice.name)) couldn't be deleted. What is left of it is still there."
    case .folderNotDeleted(let failure):
      return "\(quoted(notice.name)) wasn't deleted. \(failure.message)\(remedy(for: failure))"
    case .notAllDeleted(.notWritten):
      return "Not everything was deleted. What is left is still there."
    case .notAllDeleted(let failure):
      return "Nothing was deleted. \(failure.message)\(remedy(for: failure))"
    case .notMoved(let failure):
      return "\(quoted(notice.name)) wasn't moved. \(failure.message)"
    case .notAllMoved(.notWritten):
      return "Not everything was moved. \(FolderFailure.notWritten.message)"
    case .notAllMoved(let failure):
      return "Nothing was moved. \(failure.message)"
    case .tagNotRenamed:
      return "\(quoted(notice.name)) wasn't renamed on every recording. Check that there is enough "
        + "free space, then rename it again."
    case .tagNotRemoved:
      return
        "\(quoted(notice.name)) wasn't removed from every recording. Check that there is enough "
        + "free space, then remove it again."
    }
  }

  /// Say how to get past a `failure` to delete a Folder and keep what is in it, after a
  /// space, or nothing if there is no more to say.
  private func remedy(for failure: FolderFailure) -> String {
    guard case .namesTaken(let names) = failure else { return "" }
    return names.count == 1 ? " Rename one of the two first." : " Rename one of each two first."
  }

  /// Open the dialog that names `naming`, with its present name filled in, if the list it
  /// is in can be seen.
  private func startNaming(_ naming: Naming) {
    guard !isListHidden else { return }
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
        renameFailure =
          "\(quoted(entry.name)) wasn't renamed. Check that there is enough free space."
      case .folder(let folder):
        try library.renameFolder(folder.id, to: newName)
      case .newFolder(let place):
        try library.makeFolder(named: newName, in: place)
      case .tag(let tag): rename(tag, to: newName)
      }
      return true
    } catch {
      nameRefusal = error
      return false
    }
  }

  /// Show the sheet for `picked`, or say why it cannot be added.
  ///
  /// The sheet must not be asked for too early. The files picker hands over the file as it
  /// begins to close, and a sheet presented before it has gone is lost without a word, as
  /// it is above a dialog or another sheet that is open or closing. So it comes last:
  ///
  /// 1. The picker hands over the file, and goes on closing.
  /// 2. The Library looks at the file, which may take less time than that or more.
  /// 3. This waits until the picker, and whatever the person opened meanwhile, has gone.
  ///    A name they are typing is not lost that way either.
  /// 4. Only then is `offered` set, which presents the sheet.
  ///
  /// `checking` stays set until the end, so that no other file can be picked meanwhile, and
  /// is how a Recording shared from another app calls all of it off.
  private func check(_ picked: PickedRecording) async {
    do throws(AdditionFailure) {
      let file = try await library.examine(picked.file)
      await waitUntilNothingIsPresented(for: picked)
      guard checking === picked else { return }
      checking = nil
      offered = Offer(picked: picked, file: file)
    } catch {
      guard checking === picked else { return }
      checking = nil
      notices.append(Notice(name: picked.name, reason: .notAdded(error)))
    }
  }

  /// Return once nothing is on screen above the Library, not even on its way out, or once
  /// `picked` is no longer being looked at.
  ///
  /// SwiftUI tells of a sheet that has gone, but not of a files picker or an alert, so
  /// UIKit is asked again and again. It has to say so twice in a row, since SwiftUI may
  /// hear of it a moment later than UIKit, and presents what it is asked to a moment later
  /// too.
  private func waitUntilNothingIsPresented(for picked: PickedRecording) async {
    var timesFree = 0
    while timesFree < 2, checking === picked {
      // Before the look and not after it, so that nothing can have opened since the last.
      try? await Task.sleep(for: .milliseconds(50))
      timesFree = isPresenting || UIApplication.shared.isPresenting ? 0 : timesFree + 1
    }
  }

  /// Add the file of `offer` with the `options` the person settled on, which the next
  /// Recording starts out from.
  private func start(_ offer: Offer, options: TranscriptionOptions) {
    // The button can be tapped while the sheet closes, once more or for the first time.
    guard offered?.id == offer.id else { return }
    TranscriptionOptions.lastChosen = options
    offered = nil
    Task { await add(offer.picked, options: options) }
  }

  /// Close the sheet of `offer` and show the Entry `existing` in the list.
  private func jump(to existing: Entry.ID, from offer: Offer) {
    guard offered?.id == offer.id else { return }
    offered = nil
    highlighted = existing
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

extension UIApplication {
  /// Whether anything is presented above the app's own screen, also while it closes.
  fileprivate var isPresenting: Bool {
    let windows = connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
    return windows.contains { window in
      let presented = window.rootViewController?.presentedViewController
      // A search field in use may count as one, and sheets go above it.
      if let search = presented as? UISearchController {
        return search.presentedViewController != nil
      }
      return presented != nil
    }
  }
}
