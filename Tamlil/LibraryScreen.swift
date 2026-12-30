import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit
import UniformTypeIdentifiers

/// Show the Library, place by place, and let a person add a Recording to it from
/// Files, choosing the options for its Transcription first, sort it into
/// Folders, put Tags on Entries and list those that share them, search a place, or
/// rename or delete an Entry, a Folder or a Tag. A Recording that was shared and is not saved
/// can be saved or dismissed, and one that is not started is started with the options the person
/// chooses.
struct LibraryScreen: View {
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
    /// Entries and Folders, and what deleting them comes to. One thing alone is asked about
    /// by its name.
    case contents(Set<LibraryContent>, Deletion, name: String?)
    /// A Tag, which goes from every Entry and takes none with it.
    case tag(Tag)
    /// An Unsaved Recording with text to lose, or all of them.
    case unsaved(Dismissal)

    var question: String {
      switch self {
      case .contents(_, let deletion, let name): deletion.question(naming: name)
      case .tag(let tag): "Remove \(quoted(tag.name))?"
      case .unsaved(let dismissal): dismissal.question
      }
    }
  }

  /// Two Tags the person is asked about making one, by giving `tag` the name of
  /// `other`.
  private struct Joining {
    let tag: Tag
    let other: Tag
  }

  /// The Entries, or the one Unsaved Recording, that the person is putting Tags on or taking them
  /// off.
  private struct Tagging: Identifiable {
    let id = UUID()
    let recordings: Set<UUID>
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

  /// A Recording that is not started, whose options the person is choosing.
  private struct Starting: Identifiable {
    /// The Recording as it was when they were asked, which tells what is known of it even while
    /// the screen closes because it is gone.
    let recording: any KeptRecording

    var id: UUID { recording.id }
  }

  let library: Library<SpeechModel>
  let unsaved: UnsavedRecordings<SpeechModel>
  let player: Player

  /// The speech model, without which nothing starts.
  let loader: ModelLoader<Transcriber<SpeechModel>>

  /// What the person has to be told about an Entry that kept its old name, for
  /// the main screen to show, since they may be on any screen of the Library.
  @Binding var renameFailure: String?

  /// What could not be done with an Unsaved Recording, for the main screen to show, since
  /// they may be on its page or in the list.
  @Binding var unsavedNotices: [Notice]

  /// Set to a Recording to open its page above whatever is open here, for the
  /// person who asks for what is playing. It is set back to `nil` at once.
  @Binding var recordingToOpen: UUID?

  /// Set to a Recording that was just shared, or to the one there was with the same audio, to
  /// open it whatever the person is doing, unless they are choosing the options of another.
  /// Nothing is lost by that but a choice that was not made yet. It is set back to `nil` at once.
  @Binding var arrived: UUID?

  /// The Recording that is not started whose options the person is choosing. Only
  /// `askForOptions(of:)` sets it, once nothing else is on screen.
  @State private var starting: Starting?

  /// The one whose options are asked for as soon as that is so.
  @State private var nextToStart: UUID?

  /// How many Recordings were opened as they arrived while this was open, for the pages to go by.
  @State private var arrivalCount = 0

  /// The Entry the person has just jumped to. Setting it is what shows the Entry in the list,
  /// and it is set back to `nil` a moment later.
  @State private var highlighted: Entry.ID?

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

  /// The Folders that are open, one inside the other, and the Recording that is, if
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

  /// Whether one of the sheets has words of a Tag that are not saved. A long list may have been
  /// typed there, so nothing but the person closes it then.
  @State private var hasTypedWords = false

  /// The Tag whose words the person is changing.
  @State private var tagWithWords: Tag?

  @State private var isConfirmingJoining = false

  /// What the person was last asked about joining, which outlasts the question as
  /// `deletionCandidate` does.
  @State private var joining: Joining?

  @State private var isConfirmingDeletion = false

  /// What the person was last asked about deleting. It outlasts the question,
  /// which would otherwise lose its name while it disappears.
  @State private var deletionCandidate: DeletionCandidate?

  /// The Folder that is open, perhaps below a Recording, or `nil` on the main page.
  private var openPlace: Folder.ID? {
    path.compactMap { page in
      if case .folder(let id) = page { id } else { nil }
    }.last
  }

  /// Whether the files picker or anything else of this screen's is open above the list.
  /// It is no longer once that begins to close.
  private var isPresenting: Bool {
    isChoosing || isNaming || isNamingAgain || isConfirmingDeletion || isConfirmingJoining
      || moving != nil || tagging != nil || tagWithWords != nil || isListHidden
  }

  /// Whether the sheet of a picked file or of a Recording that is not started lies above the list,
  /// where a dialog about what is in it would have no place. A menu opened before that may still
  /// ask for one.
  private var isListHidden: Bool { offered != nil || starting != nil }

  // In parts, since the compiler gives up on all of it as one expression.
  var body: some View { followingChanges(sheets(above: questions(above: pages))) }

  /// Show the main page, and what is opened from there one above another.
  private var pages: some View {
    NavigationStack(path: $path) {
      placeScreen(for: nil)
        .navigationDestination(for: OpenPage.self) { page in
          switch page {
          case .folder(let id): placeScreen(for: id)
          case .recording(let id, let openingWords):
            RecordingScreen(
              library: library, unsaved: unsaved, player: player, id: id,
              openingWords: openingWords, isOnTop: path.last == page,
              arrivalCount: arrivalCount,
              onRename: { startNaming(.entry($0)) }, onTag: { startTagging([id]) },
              onStart: { askForOptions(of: id) },
              onSave: { save(id) }, onDismiss: { startDismissing(id) }
            )
            // One that arrives takes the place of another, and is a page of its own.
            .id(id)
          case .about: AboutScreen(loader: loader)
          case .settings: SettingsScreen()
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
  }

  /// Add the files picker, and what is asked in a dialog.
  private func questions(above content: some View) -> some View {
    content
      .fileImporter(isPresented: $isChoosing, allowedContentTypes: UTType.recordings) {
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
        case .contents(let contents, let deletion, let name):
          if deletion.offersToKeep {
            Button(deletion.keepText) { delete(contents, named: name, keepingContents: true) }
          }
          Button(deletion.deleteText, role: .destructive) {
            // What has nothing in it as far as the person knows takes nothing with it.
            delete(contents, named: name, keepingContents: !deletion.offersToKeep)
          }
        case .tag(let tag):
          Button("Remove", role: .destructive) { remove(tag) }
        case .unsaved(let dismissal):
          switch dismissal.scope {
          case .one(let id): Button("Dismiss", role: .destructive) { dismiss(id) }
          case .all: Button("Dismiss All", role: .destructive) { dismissAll(in: dismissal) }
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
            + "become one with it\(joinedWords(of: joining)). This can't be undone.")
      }
  }

  private func sheets(above content: some View) -> some View {
    content
      // Selecting ends with it, since what is selected may have left the list with
      // the Tags it had.
      .sheet(item: $tagging, onDismiss: { withSystemAnimation { isSelecting = false } }) {
        tagging in
        TagsSheet(library: library, recordings: tagging.recordings) { self.tagging = nil }
          .environment(\.hasTypedWords, $hasTypedWords)
      }
      .sheet(item: $tagWithWords) { tag in
        TagWordsSheet(library: library, tag: tag) { tagWithWords = nil }
          .environment(\.hasTypedWords, $hasTypedWords)
      }
      .sheet(item: $offered) { offer in
        NewRecordingSheet(
          library: library, picked: offer.picked, file: offer.file,
          start: { start(offer, options: $0, tags: $1) },
          jump: { jump(to: $0, from: offer) },
          cancel: { offered = nil }
        )
        .environment(\.hasTypedWords, $hasTypedWords)
      }
      .sheet(item: $starting) { starting in
        NotStartedSheet(
          library: library, recording: starting.recording, isSaved: entry(starting.id) != nil,
          start: { start(starting, options: $0, tags: $1) },
          close: { self.starting = nil }
        )
        .environment(\.hasTypedWords, $hasTypedWords)
      }
      .sheet(item: $moving) { moving in
        MoveScreen(
          library: library, contents: moving.contents, origins: moving.origins,
          move: { move(moving, to: $0) },
          cancel: { self.moving = nil }
        )
      }
      .onChange(of: isListHidden) {
        // The keyboard of a search would stay above the sheet.
        guard isListHidden else { return }
        putKeyboardAway()
      }
  }

  /// Keep what is shown in step with what becomes of the Library and what arrives.
  private func followingChanges(_ content: some View) -> some View {
    content
      .onChange(of: library.tags.map(\.id)) { _, remaining in
        picked.formIntersection(remaining)
      }
      .onChange(of: library.entries.map(\.id)) { former, remaining in
        // A new Entry without the picked Tags would be missing from the list.
        let listed = library.entries(with: picked).map(\.id)
        if !picked.isEmpty, !Set(remaining).subtracting(former).isSubset(of: listed) {
          picked = []
          // What is selected may be in Folders, out of sight from then on.
          isSelecting = false
        }
        leaveWhatIsGone()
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
        if case .contents(let contents, let deletion, _) = deletionCandidate,
          library.deletion(entries: contents.entries, folders: contents.folders) != deletion
        {
          isConfirmingDeletion = false
        }
      }
      .onChange(of: unsaved.recordings.map(\.id)) { leaveWhatIsGone() }
      .onChange(of: isStartingOutdated) {
        if isStartingOutdated { starting = nil }
      }
      .onChange(of: isDismissalOutdated) {
        if isDismissalOutdated { isConfirmingDeletion = false }
      }
      .onChange(of: path) { isSelecting = false }
      .onChange(of: recordingToOpen) {
        guard let recording = recordingToOpen else { return }
        recordingToOpen = nil
        // These would stay above it. As when a Recording is shared, nothing changes.
        offered = nil
        starting = nil
        moving = nil
        tagging = nil
        open(recording)
      }
      .onChange(of: arrived, initial: true) {
        guard let recording = arrived else { return }
        arrived = nil
        // What they are filling in stays, and this one is in the list.
        guard starting == nil, nextToStart == nil else { return }
        arrivalCount += 1
        closeWhatIsPresented()
        putKeyboardAway()
        if OpenRecording(recording, in: library, or: unsaved)?.opensOptions == true {
          askForOptions(of: recording)
        } else {
          openInPlaceOfUnsaved(recording)
        }
      }
      .onChange(of: highlighted) {
        // The Entry is shown in the list of the place it is in, which may not be
        // open, or be covered by a page, or be left out by a search or for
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
      library: library, unsaved: unsaved, place: place, notices: shownNotices,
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

  /// Whether files are being looked at, added or, once they were shared, taken in.
  private var hasNews: Bool { checking != nil || isAdding }

  private var isAdding: Bool { additionsUnderway > 0 || unsaved.arrivalsUnderway > 0 }

  /// What there is to say at the top of the list: how things went that the person
  /// did before, and why nothing starts while the speech model is not there.
  private var shownNotices: [NoticeContent] {
    var shown = notices.map { notice in
      notice.content(in: library, jump: { highlighted = $0 }, dismiss: { dismiss(notice) })
    }
    if let text = loader.status.notice {
      let kind: NoticeContent.Kind = loader.status == .failed ? .problem : .underway
      shown.append(NoticeContent(id: "model: \(text)", text: text, kind: kind))
    }
    return shown
  }

  /// Whether a search is on that has found nothing yet, not even for the words before.
  private var isFirstSearchUnderway: Bool {
    library.isSearching && library.searchResults == nil
  }

  /// Say what is going on that the person has to wait for: a file being added or taken in,
  /// or a search.
  private var news: some View {
    VStack(spacing: Theme.Distance.besideText) {
      if checking != nil {
        ProgressView("Checking…")
          .inks()
      } else if isAdding {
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

  /// Open the page of the Recording `id`, or go back to it if it is open below
  /// another, so that going back from it leads to where the person was.
  private func open(_ id: UUID) {
    let index = path.lastIndex { page in
      if case .recording(id, _) = page { true } else { false }
    }
    if let index {
      path.removeSubrange((index + 1)...)
    } else {
      path.append(.recording(id, openingWords: nil))
    }
  }

  /// Open the page of the Recording `id` as `open(_:)` does, in place of that of an Unsaved
  /// Recording, or there would be a page to leave for each when several are shared one after
  /// another. If it is the same one, its page stays.
  private func openInPlaceOfUnsaved(_ id: UUID) {
    if case .recording(let former, _)? = path.last, former != id, entry(former) == nil {
      path.removeLast()
    }
    open(id)
  }

  /// Close every sheet and dialog, the files picker included, and drop a file that is being
  /// looked at. Nothing changes that the person had not settled yet. A file still on its way
  /// into the Library goes on. Only a sheet with words of a Tag that are not saved stays open above
  /// whatever comes.
  private func closeWhatIsPresented() {
    isChoosing = false
    checking = nil
    isNaming = false
    isNamingAgain = false
    isConfirmingDeletion = false
    isConfirmingJoining = false
    moving = nil
    guard !hasTypedWords else { return }
    offered = nil
    tagging = nil
    tagWithWords = nil
  }

  private func putKeyboardAway() {
    UIApplication.shared.sendAction(
      #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }

  /// Close the page of any Recording that was deleted or dismissed, for nothing to go on
  /// showing it. One that was saved is still there, as an Entry.
  private func leaveWhatIsGone() {
    path.removeAll { page in
      guard case .recording(let id, _) = page else { return false }
      return OpenRecording(id, in: library, or: unsaved) == nil
    }
  }

  // MARK: - Recordings that are not started

  /// Let the person choose the options of the Recording `id`, unless it is gone or started by then,
  /// or they are choosing those of another.
  ///
  /// The sheet comes once nothing is on screen above the Library. When a Recording arrives, what
  /// was open is closing, and a sheet that is asked for before it has gone is lost, as `check(_:)`
  /// tells. So it might be after a tap that comes while the last sheet closes. Words of a Tag that
  /// are not saved stay open for as long as the person takes.
  private func askForOptions(of id: UUID) {
    guard starting == nil, nextToStart == nil, notStarted(id) != nil else { return }
    nextToStart = id
    Task {
      await waitUntilNothingIsPresented(while: { notStarted(id) != nil })
      nextToStart = nil
      guard !isListHidden, let open = notStarted(id) else { return }
      starting = Starting(recording: open.recording)
    }
  }

  /// Return the Recording `id` with whoever keeps it by now, if it is still not started.
  private func notStarted(_ id: UUID) -> OpenRecording? {
    OpenRecording(id, in: library, or: unsaved).flatMap {
      $0.recording.state == .notStarted ? $0 : nil
    }
  }

  /// Whether the person is choosing the options of a Recording that is gone or was started.
  private var isStartingOutdated: Bool { starting.map { notStarted($0.id) == nil } ?? false }

  /// Start the Recording of `starting` with the `options` the person settled on, which the next
  /// one begins with, and with `tags` as all its Tags, and open its page.
  private func start(_ starting: Starting, options: TranscriptionOptions, tags: Set<Tag.ID>) {
    // The button can be tapped while the sheet closes, once more or for the first time.
    guard self.starting?.id == starting.id else { return }
    self.starting = nil
    // It may have been saved meanwhile, which leaves it with another keeper.
    guard let open = notStarted(starting.id) else { return }
    TranscriptionOptions.lastChosen = options
    open.keeper.start(starting.id, options: options, tags: tags)
    openInPlaceOfUnsaved(starting.id)
  }

  // MARK: - Unsaved Recordings

  /// Save the Unsaved Recording `id`, whose page goes on as that of its Entry, or say why it is
  /// not saved.
  private func save(_ id: UnsavedRecording.ID) {
    guard let recording = unsavedRecording(id) else { return }
    dropOutdatedUnsavedNotices()
    Task {
      switch await unsaved.save(id) {
      case .added: AccessibilityNotification.Announcement("Saved to Library").post()
      case .failed(let failure):
        unsavedNotices.append(Notice(name: recording.name, reason: .notSaved(id, failure)))
      // Another Entry never holds the same audio.
      case .alreadySaved, nil: break
      }
    }
  }

  /// Dismiss the Unsaved Recording `id`, after asking if there is text to lose.
  private func startDismissing(_ id: UnsavedRecording.ID) {
    guard let recording = unsavedRecording(id) else { return }
    if let dismissal = recording.dismissal {
      confirmDeletion(of: .unsaved(dismissal))
    } else {
      dismiss(id)
    }
  }

  private func dismiss(_ id: UnsavedRecording.ID) {
    guard let recording = unsavedRecording(id) else { return }
    dropOutdatedUnsavedNotices()
    do {
      try withSystemAnimation { try unsaved.dismiss(id) }
    } catch {
      unsavedNotices.append(Notice(name: recording.name, reason: .notDismissed(id)))
    }
  }

  /// Save every Unsaved Recording, or say in one notice that some had to stay.
  private func saveAll() {
    dropOutdatedUnsavedNotices()
    Task {
      guard let reason = await unsaved.saveAll() else {
        AccessibilityNotification.Announcement("Saved to Library").post()
        return
      }
      // Asked for twice, it comes to the same twice.
      unsavedNotices.removeAll { $0.reason == reason }
      unsavedNotices.append(Notice(name: "", reason: reason))
    }
  }

  /// Dismiss every Unsaved Recording that the person was asked about in `dismissal`, or say that
  /// some are still there.
  private func dismissAll(in dismissal: Dismissal) {
    dropOutdatedUnsavedNotices()
    if let reason = withSystemAnimation({ unsaved.dismissAll(in: dismissal) }) {
      unsavedNotices.append(Notice(name: "", reason: reason))
    }
  }

  /// Whether the person was last asked about dismissing something, and that question is no longer
  /// about what there is.
  private var isDismissalOutdated: Bool {
    guard case .unsaved(let dismissal) = deletionCandidate else { return false }
    return !dismissal.holds(for: unsaved.recordings)
  }

  private func unsavedRecording(_ id: UnsavedRecording.ID) -> UnsavedRecording? {
    unsaved.recordings.first { $0.id == id }
  }

  /// Take away what was said about saving or dismissing, which the next time makes old news.
  /// That a file was not kept stays, since the person has yet to share it again.
  private func dropOutdatedUnsavedNotices() {
    unsavedNotices.removeAll { $0.reason != .notKept }
  }

  /// Go on to what the person asked for in the list of `place`.
  private func handle(_ request: LibraryRequest, in place: Folder.ID?) {
    switch request {
    case .about:
      // The menu may have been opened before the sheet of a file covered the list.
      if !isListHidden { path.append(.about) }
    case .settings:
      if !isListHidden { path.append(.settings) }
    case .addFile: chooseFile(for: place)
    case .newFolder: startNaming(.newFolder(in: place))
    // Each is looked up, since it may have changed after the menu was opened.
    case .rename(.folder(let id)):
      if let folder = library.folder(id) { startNaming(.folder(folder)) }
    case .rename(.entry(let id)):
      if let entry = entry(id) { startNaming(.entry(entry)) }
    case .delete(let content):
      if name(of: content) != nil { confirmDeletion(of: [content]) }
    case .move(let content): startMoving([content], from: place)
    case .tag(let id): startTagging([id])
    case .editWords(let tag): if !isListHidden { tagWithWords = tag }
    case .start(let id): askForOptions(of: id)
    case .save(let id): save(id)
    case .dismiss(let id): startDismissing(id)
    case .saveAll: saveAll()
    case .dismissAll:
      if let dismissal = unsaved.dismissalOfAll { confirmDeletion(of: .unsaved(dismissal)) }
    case .renameTag(let tag): startNaming(.tag(tag))
    case .removeTag(let tag): confirmDeletion(of: .tag(tag))
    case .moveSelection: startMoving(selection, from: place)
    case .tagSelection: startTagging(selection.entries)
    case .deleteSelection: confirmDeletion(of: selection)
    }
  }

  /// Let the person pick a Recording from Files to add to `place`.
  private func chooseFile(for place: Folder.ID?) {
    guard !isListHidden, checking == nil else { return }
    notices = []
    placeToAdd = place
    isChoosing = true
  }

  /// Let the person put Tags on `recordings` or take them off.
  private func startTagging(_ recordings: Set<UUID>) {
    guard !isListHidden else { return }
    tagging = Tagging(recordings: recordings)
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
      // The names can be changed all the same.
      case .unreadableTags: break
      }
    }
  }

  /// Say that the words of both Tags are kept when they are joined, if there are any.
  private func joinedWords(of joining: Joining) -> String {
    let words = library.words(of: joining.tag.id) + library.words(of: joining.other.id)
    return words.isEmpty ? "" : ", with the words of both"
  }

  /// Take `tag` off every Recording, and say so if it could not be done.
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
    case .contents(_, let deletion, _):
      deletion.explanation
    case .tag(let tag):
      library.removalText(of: tag.id)
    case .unsaved(let dismissal): dismissal.explanation
    }
  }

  private func confirmDeletion(of contents: Set<LibraryContent>) {
    confirmDeletion(
      of: .contents(
        contents, library.deletion(entries: contents.entries, folders: contents.folders),
        name: onlyName(of: contents)))
  }

  private func confirmDeletion(of candidate: DeletionCandidate) {
    guard !isListHidden else { return }
    deletionCandidate = candidate
    isConfirmingDeletion = true
  }

  /// Delete everything in `contents`, moving what is in its Folders up one level if that
  /// is to be kept, and say so if it could not all be done. `name` is that of one thing alone.
  private func delete(_ contents: Set<LibraryContent>, named name: String?, keepingContents: Bool) {
    guard let failure = failureToDelete(contents, keepingContents: keepingContents) else { return }
    let reason: NoticeReason
    if contents.count > 1 {
      reason = .notAllDeleted(failure)
    } else if let id = contents.entries.first {
      reason = .notDeleted(id)
    } else {
      reason = .folderNotDeleted(failure)
    }
    notices.append(Notice(name: name ?? "", reason: reason))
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
    let name = onlyName(of: moving.contents)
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

  /// Return the name of the one thing in `contents`, or `nil` if there are several.
  private func onlyName(of contents: Set<LibraryContent>) -> String? {
    contents.count == 1 ? contents.first.flatMap(name(of:)) : nil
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
      await waitUntilNothingIsPresented(while: { checking === picked })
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
  /// it is no longer to be waited for, as `isWanted` says.
  ///
  /// SwiftUI tells of a sheet that has gone, but not of a files picker or an alert, so
  /// UIKit is asked again and again. It has to say so twice in a row, since SwiftUI may
  /// hear of it a moment later than UIKit, and presents what it is asked to a moment later
  /// too.
  private func waitUntilNothingIsPresented(while isWanted: () -> Bool) async {
    var timesFree = 0
    while timesFree < 2, isWanted() {
      // Before the look and not after it, so that nothing can have opened since the last.
      try? await Task.sleep(for: .milliseconds(50))
      timesFree = isPresenting || UIApplication.shared.isPresenting ? 0 : timesFree + 1
    }
  }

  /// Add the file of `offer` with the `options` the person settled on, which the next
  /// Recording starts out from.
  private func start(_ offer: Offer, options: TranscriptionOptions, tags: Set<Tag.ID>) {
    // The button can be tapped while the sheet closes, once more or for the first time.
    guard offered?.id == offer.id else { return }
    TranscriptionOptions.lastChosen = options
    offered = nil
    Task { await add(offer.picked, options: options, tags: tags) }
  }

  /// Close the sheet of `offer` and show the Entry `existing` in the list.
  private func jump(to existing: Entry.ID, from offer: Offer) {
    guard offered?.id == offer.id else { return }
    offered = nil
    highlighted = existing
  }

  /// Add `picked` to the Library, and say so if nothing new was saved.
  private func add(
    _ picked: PickedRecording, options: TranscriptionOptions, tags: Set<Tag.ID>
  ) async {
    // The file can be read only while `picked` exists, and the addition may
    // have to wait for another before it reads it.
    defer { withExtendedLifetime(picked) {} }
    additionsUnderway += 1
    defer { additionsUnderway -= 1 }

    switch await library.add(picked.file, to: picked.place, options: options, tags: tags) {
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
