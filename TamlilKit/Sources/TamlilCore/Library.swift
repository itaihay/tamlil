import Foundation
import Observation

/// Keep the Recordings a person adds, transcribe them one after another, hold
/// on to their Transcripts, or to one that was made elsewhere, and keep them
/// sorted into the person's Folders and under their Tags.
///
/// Everything a screen shows of an Entry comes from here, and everything here
/// is on disk before it is shown, except how far the running Transcription
/// has got and the text it has recognized so far. A Library made on a
/// directory that an earlier one used therefore carries on from where that one
/// was closed.
///
/// Make only one Library at a time for a directory: a second would take the
/// Entry the first is transcribing for one that was interrupted.
@MainActor
@Observable
public final class Library<R: Recognizer & Sendable> {
  /// One Entry as the Library holds it: what is on disk, and how far its
  /// Transcription has got.
  private struct Record {
    let id: UUID
    var details: EntryDetails
    var progress = 0.0
    var liveText = LiveText()
    var hasSummary = false
    var summaryStage = SummaryStage.idle

    var entry: Entry {
      Entry(
        id: id, name: details.name, dateAdded: details.dateAdded, length: details.length,
        openingLine: openingLine, state: details.state, progress: progress,
        liveText: liveText, options: details.options, tags: tags,
        hasSummary: hasSummary, summaryStage: summaryStage)
    }

    var tags: [Tag] { details.tags ?? [] }

    /// Whether there is something to find out about it that is kept with every Entry now.
    var isIncomplete: Bool {
      details.length == nil || details.state == .finished && details.openingLine == nil
    }

    /// Its opening line, unless there was no speech.
    private var openingLine: String? {
      details.openingLine.flatMap { $0.isEmpty ? nil : $0 }
    }

    func has(_ tag: Tag.ID) -> Bool { tags.contains { $0.id == tag } }

    /// Whether it has every one of `tags`.
    func hasAll(_ tags: Set<Tag.ID>) -> Bool { tags.allSatisfy(has) }
  }

  /// Every Entry, the most recently added first.
  public var entries: [Entry] { records.map(\.entry) }

  /// Whether it holds nothing at all, neither an Entry nor a Folder.
  public var isEmpty: Bool { records.isEmpty && tree.folders(in: nil).isEmpty }

  /// Whether any Entry is waiting or being transcribed.
  public var isUnderway: Bool { records.contains { $0.entry.isUnderway } }

  /// How many Entries are waiting for a Transcription or a Summary or getting one, all of
  /// them ahead of one that is yet to be added.
  public var underwayCount: Int {
    records.count { $0.entry.isUnderway || $0.summaryStage.isUnderway }
  }

  /// The Entries, kept in the order of `entries`.
  private var records: [Record]

  private var tree: FolderTree

  /// Whether the Folders on disk were understood. If not, they are left as they
  /// are, and none is shown or made.
  @ObservationIgnored private let canChangeFolders: Bool

  @ObservationIgnored private let folder: LibraryFolder
  @ObservationIgnored private let model: ModelID
  @ObservationIgnored private let line: Line<R>
  @ObservationIgnored private let player: Player?
  @ObservationIgnored private let writer: (any SummaryWriter)?

  /// The Transcription of each Entry that has one in the Line, until it ends.
  @ObservationIgnored private var transcriptions: [UUID: Transcription] = [:]

  /// The Summary of each Entry that has one in the Line, until it ends.
  @ObservationIgnored private var summaries: [UUID: SummaryWork] = [:]

  /// How often the Summary of each Entry has changed since the Library was opened.
  @ObservationIgnored private var summaryRevisions: [UUID: Int] = [:]

  /// The addition asked for last, which the next one waits for.
  @ObservationIgnored private var lastAddition: Task<Addition, Never>?

  /// The words being searched for, while a search is on.
  private var words: SearchWords?

  /// The Folder that is searched, or `nil` for the whole Library.
  private var searchedPlace: Folder.ID?

  /// The Tags that what is found has to have.
  private var searchedTags: Set<Tag.ID> = []

  /// What the last search to be done found out about each Entry, and the words
  /// it was for, which are the ones before `words` while those are looked for.
  private var completed: (words: SearchWords, findings: [Entry.ID: Finding])?

  /// What does the searching while a search is on, and holds the Transcripts.
  @ObservationIgnored private var searcher: EntrySearcher?

  /// The look through the Entries that was begun last.
  @ObservationIgnored private var lookup: Task<Void, Never>?

  /// Open the Library kept in `directory`, and carry on with the Entries that
  /// were waiting when it was last closed.
  ///
  /// Its Entries are transcribed through `line`, and stay waiting if the speech
  /// model cannot be loaded. `model` identifies the model behind it, for the
  /// Transcripts it makes. `player` is what the Entries are played by, and is
  /// stopped before the audio of the one it plays is deleted. `writer` writes their
  /// Summaries, and without one none is made.
  public init(
    directory: URL, model: ModelID, line: Line<R>, player: Player? = nil,
    writer: (any SummaryWriter)? = nil
  ) {
    let folder = LibraryFolder(directory: directory)
    self.folder = folder
    self.model = model
    self.line = line
    self.player = player
    self.writer = writer

    let savedTree = try? folder.readFolders()
    canChangeFolders = savedTree != nil
    tree = savedTree ?? FolderTree()

    folder.removeLeftovers()
    records = folder.readAll().map {
      Record(id: $0.id, details: $0.details, hasSummary: folder.summary(of: $0.id) != nil)
    }
    records.sort(by: Self.isNewer)
    unifyTags()

    // Whatever stopped the app may have been the Recording itself, so these
    // are left for the person to try again and not taken up at every launch.
    for record in records where record.details.state == .transcribing {
      move(record.id, to: .interrupted)
    }
    joinLine()
    completeEntries()
  }

  /// Find out what a person wants to know of `recording` before they add it: its length,
  /// its size, and whether the Library holds the same audio already, perhaps under another
  /// name.
  ///
  /// This saves nothing. An Entry still being added is waited for and counts. The file may
  /// be one the person picked from outside the app's sandbox.
  ///
  /// - Throws: What adding it would fail with, as far as that can be told by now.
  public func examine(_ recording: URL) async throws(AdditionFailure) -> ExaminedFile {
    _ = await lastAddition?.value
    let outcome: Result<ExaminedFile, AdditionFailure> = await withAccess(to: recording) {
      guard let digest = try? await folder.digest(of: recording) else {
        return .failure(.notSaved)
      }
      let size = await folder.size(of: recording)
      do {
        let length = try await folder.length(of: recording)
        return .success(
          ExaminedFile(length: length, size: size, existing: record(holding: digest)?.entry))
      } catch {
        // Adding one that is there already would not get as far as opening it.
        guard let existing = record(holding: digest)?.entry else {
          return .failure(.unreadableRecording)
        }
        return .success(ExaminedFile(length: nil, size: size, existing: existing))
      }
    }
    return try outcome.get()
  }

  /// Save a copy of `recording` as a new Entry in `place` with these `options`
  /// and put it at the end of the queue, unless the Library already holds the
  /// same audio, wherever that is.
  ///
  /// If `place` is deleted before the copy is made, the Entry is on the main
  /// page.
  ///
  /// It returns once the copy is made, without waiting for the Transcription.
  /// The file may be one the person picked from outside the app's sandbox.
  public func add(
    _ recording: URL, to place: Folder.ID? = nil, options: TranscriptionOptions
  ) async -> Addition {
    await addInTurn(recording, to: place, transcript: nil, options: options)
  }

  /// Save a copy of `recording` together with the `transcript` already made of
  /// it, as a new Entry that is finished and has these `options`, unless the
  /// Library already holds the same audio. That Entry is then left as it is,
  /// whether or not it has a Transcript. The new one is on the main page.
  ///
  /// The `summary` of the Transcript goes with it, if there is one. One that is still being
  /// made is finished in the new Entry.
  ///
  /// Nothing is transcribed, so this neither joins the queue nor asks to run in
  /// the background. The Transcript has to come from the model this Library was
  /// opened with. Once begun, the saving goes on to its end even if the task
  /// that asked for it is cancelled.
  public func save(
    _ recording: URL, with transcript: Transcript, summary: UnsavedSummary? = nil,
    options: TranscriptionOptions
  ) async -> Addition {
    let addition = await addInTurn(recording, to: nil, transcript: transcript, options: options)
    guard let summary, case .added(let added) = addition else { return addition }
    takeOver(summary, for: added.id)
    return record(added.id).map { .added($0.entry) } ?? addition
  }

  /// Stop the Transcription of the Entry `id`, or skip its turn if it is still
  /// waiting. Any other Entry is left as it is.
  public func cancel(_ id: Entry.ID) {
    guard let record = record(id), record.entry.isUnderway else { return }
    // One that no speech model could be loaded for is waiting outside the Line.
    guard let transcription = transcriptions[id] else {
      move(id, to: .cancelled)
      return
    }
    transcription.cancel()
  }

  /// Transcribe the Entry `id` again from its saved audio, next in turn, if its
  /// Transcription ended without a Transcript.
  public func tryAgain(_ id: Entry.ID) {
    guard let record = record(id), record.entry.canBeTriedAgain else { return }
    move(id, to: .waiting, turn: (turns.min() ?? 0) - 1)
    joinLine(with: id, .next)
    joinLine()
  }

  /// Give the Entry `id` the name `name`, without any space or line breaks
  /// around it, and return whether that was saved.
  ///
  /// Nothing else about the Entry changes, and a Transcription that is waiting
  /// or running goes on. When this returns false the Entry keeps the name it
  /// had: the new one could not be written to disk, or was blank.
  public func rename(_ id: Entry.ID, to name: String) -> Bool {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, var details = record(id)?.details else { return false }
    details.name = name
    guard (try? folder.write(details, of: id)) != nil else { return false }
    update(id) { $0.details = details }
    return true
  }

  /// Remove the Entry `id` for good, with its audio, its Transcripts and its
  /// Summary, stopping its Transcription or skipping its turn if it is underway,
  /// stopping its Summary if one is being made, and stopping it if it is playing.
  ///
  /// The same audio can then be added again as a new Entry.
  ///
  /// - Throws: When the files cannot be removed. The Entry is then left as it
  ///   was, and so is its Transcription. If it was playing it is paused.
  public func delete(_ id: Entry.ID) throws {
    guard record(id) != nil else { return }
    player?.letGo(of: .entry(id))
    // Of the rest, the only step that can fail goes first. A running
    // Transcription has no chance to miss its audio, because it is stopped
    // before anything else happens on this actor.
    try folder.remove(id)
    player?.forget(.entry(id))
    records.removeAll { $0.id == id }
    transcriptions[id]?.cancel()
    summaries[id]?.cancel()
  }

  /// Show the Transcript of the Entry `id` with or without timestamps from now
  /// on, which leaves the Transcript itself as it is.
  ///
  /// The choice holds until the app is closed even if it cannot be written to
  /// disk, since what is at stake is only how the text looks.
  public func includeTimestamps(_ included: Bool, in id: Entry.ID) {
    update(id) { $0.details.includesTimestamps = included }
    guard let record = record(id) else { return }
    try? folder.write(record.details, of: id)
  }

  /// Read the Transcript of the Entry `id`, or return `nil` if it has none that
  /// can be read.
  public func transcript(of id: Entry.ID) -> Transcript? {
    folder.transcript(of: id, preferring: model)
  }

  /// Return where the audio of the Entry `id` is, for it to be played, whatever
  /// the state of its Transcription, or `nil` if there is no such Entry.
  public func audio(of id: Entry.ID) -> URL? {
    record(id).map { folder.audio(of: id, details: $0.details) }
  }

  // MARK: - Summaries

  /// Read the Summary of the Entry `id`, or return `nil` if it has none that can be read.
  public func summary(of id: Entry.ID) -> Summary? { folder.summary(of: id) }

  /// Make a Summary of the Entry `id` from its Transcript, helped by what the person wrote
  /// of the Recording in `description`, if anything.
  ///
  /// It goes to the end of the Line, and this returns at once. `Entry.summaryStage` tells
  /// how far it is. Call it from the foreground, for it to go on in the background. Nothing happens if
  /// there is no speech to summarize, or if a Summary of the Entry is being made already.
  public func summarize(_ id: Entry.ID, description: String?) {
    guard let writer, summaries[id] == nil, record(id)?.entry.canBeSummarized == true,
      let transcript = transcript(of: id)
    else { return }
    let request = SummaryRequest(
      summarizing: transcript.text(includingTimestamps: false), description: description)
    let work = line.summarize(request, with: writer, .atEnd, for: .screen)
    update(id) { $0.summaryStage = .waiting }
    follow(work, for: request, by: writer.model, of: id)
  }

  /// Return what makes and holds a Summary of `transcript`, whose Recording is not in the
  /// Library, or `nil` if there is no speech in it to summarize.
  public func unsavedSummary(of transcript: Transcript) -> UnsavedSummary? {
    guard let writer, !transcript.openingLine.isEmpty else { return nil }
    return UnsavedSummary(of: transcript, by: writer.model) { [line] request in
      line.summarize(request, with: writer, .atEnd, for: .screen)
    }
  }

  /// Stop making the Summary of the Entry `id`, or skip its turn if it is still waiting.
  /// The Entry is then as it was before.
  public func cancelSummary(_ id: Entry.ID) { summaries[id]?.cancel() }

  /// Keep the Entry `id` up to date with the `work` on its Summary, and save what comes of
  /// it.
  private func follow(
    _ work: SummaryWork, for request: SummaryRequest, by model: ModelID, of id: UUID
  ) {
    summaries[id] = work
    work.onStart = { self.update(id) { $0.summaryStage = .making(SummaryUpdate(fraction: 0)) } }
    work.onUpdate = { latest in self.update(id) { $0.summaryStage = .making(latest) } }
    work.onEnd = { ending in
      self.summaries[id] = nil
      switch Summary.made(by: model, for: request, ending: ending) {
      case .success(let summary): self.keep(summary, of: id)
      case .failure(let failure): self.update(id) { $0.summaryStage = .ended(failure) }
      }
    }
  }

  /// Save `summary` as that of the Entry `id`, in place of any it had.
  private func keep(_ summary: Summary, of id: UUID) {
    do {
      try folder.write(summary, of: id)
      summaryRevisions[id, default: 0] += 1
      update(id) {
        $0.hasSummary = true
        $0.summaryStage = .idle
      }
      searchEntries()
    } catch {
      update(id) { $0.summaryStage = .ended(.notSaved) }
    }
  }

  /// Make what `unsaved` holds, and what it is having made, the new Entry `id`'s.
  private func takeOver(_ unsaved: UnsavedSummary, for id: UUID) {
    if let summary = unsaved.summary { keep(summary, of: id) }
    guard let making = unsaved.making, let writer else { return }
    update(id) { $0.summaryStage = unsaved.stage }
    follow(making.work, for: making.request, by: writer.model, of: id)
    unsaved.handOver()
  }

  // MARK: - Folders

  /// Return the Folders directly in `place`, by name.
  public func folders(in place: Folder.ID?) -> [Folder] {
    present(tree.folders(in: place))
  }

  /// Return the Folder `id`, wherever it is, or `nil` if there is none.
  public func folder(_ id: Folder.ID) -> Folder? {
    tree.folder(id).flatMap { present([$0]).first }
  }

  /// Return the Entries directly in `place`, the most recently added first.
  public func entries(in place: Folder.ID?) -> [Entry] {
    let place = tree.existing(place)
    return records.filter { tree.existing($0.details.folder) == place }.map(\.entry)
  }

  /// Return the Folders to open one after another, from the main page, to get to
  /// the Entry `id`: none if it is on the main page itself.
  public func path(to id: Entry.ID) -> [Folder.ID] {
    tree.path(to: record(id)?.details.folder)
  }

  /// Make a Folder named `name` in `place`, and return its id.
  ///
  /// The name loses the spaces and line breaks around it. Nothing is made when
  /// this throws.
  @discardableResult
  public func makeFolder(
    named name: String, in place: Folder.ID?
  ) throws(FolderFailure) -> Folder.ID {
    var changed = tree
    let id = try changed.make(named: name, in: place)
    try save(changed)
    return id
  }

  /// Give the Folder `id` the name `name`, without the spaces and line breaks
  /// around it. It keeps the name it had when this throws.
  public func renameFolder(_ id: Folder.ID, to name: String) throws(FolderFailure) {
    var changed = tree
    try changed.rename(id, to: name)
    try save(changed)
  }

  /// Put these Entries and Folders in `place`, each Folder with all that is in
  /// it. Transcriptions go on undisturbed.
  ///
  /// - Throws: `notWritten` when writing failed partway, and what was moved by
  ///   then stays moved. After any other failure nothing has moved.
  public func move(
    entries: Set<Entry.ID>, folders: Set<Folder.ID>, to place: Folder.ID?
  ) throws(FolderFailure) {
    try checkFoldersCanChange()
    var changed = tree
    try changed.move(folders, to: place)
    // What is moved into the place being searched has yet to be looked at.
    defer { searchEntries() }
    if !folders.isEmpty { try save(changed) }
    try moveEntries(entries, to: place)
  }

  /// Delete the Folder `id` alone, and move what is directly in it to where it
  /// was.
  ///
  /// - Throws: `namesTaken` when an inner Folder has the name of one that is
  ///   there already, and nothing has changed. After `notWritten` the Folder is
  ///   still there, with what has yet to be moved.
  public func deleteFolderKeepingContents(_ id: Folder.ID) throws(FolderFailure) {
    try delete(entries: [], folders: [id], keepingContents: true)
  }

  /// Delete the Folder `id` with every Folder and Entry inside it, the Entries as
  /// `delete(_:)` does.
  ///
  /// - Throws: `notWritten` when something could not be deleted. The Folder is
  ///   then still there, with what is left in it.
  public func deleteFolderWithContents(_ id: Folder.ID) throws(FolderFailure) {
    try delete(entries: [], folders: [id], keepingContents: false)
  }

  /// Delete these Entries as `delete(_:)` does, and these Folders. What is in the
  /// Folders is deleted too or, when `keepingContents`, moves up to the first place
  /// that is left, except for what was chosen itself.
  ///
  /// - Throws: `namesTaken` when two Folders of one name would end up in one place,
  ///   and nothing has changed. After `notWritten` some of it may be gone: every
  ///   Folder is then still there, with what is left in it, and doing the same again
  ///   finishes it.
  public func delete(
    entries: Set<Entry.ID>, folders: Set<Folder.ID>, keepingContents: Bool
  ) throws(FolderFailure) {
    let folders = folders.filter { tree.existing($0) != nil }
    var changed = tree
    var doomed = entries
    var kept: [(entries: Set<Entry.ID>, place: Folder.ID?)] = []
    for id in folders {
      if keepingContents {
        kept.append(
          (Set(self.entries(in: id).map(\.id)), tree.place(above: id, without: folders)))
      } else {
        changed.removeWithInner(id)
        doomed.formUnion(records(inside: id).map(\.id))
      }
    }
    // Refused before anything is gone.
    if keepingContents { try changed.removeKeepingInner(folders) }

    // These go first, so that a phone that is full has room to write the rest.
    for record in records where doomed.contains(record.id) {
      guard (try? delete(record.id)) != nil else { throw .notWritten }
    }
    guard !folders.isEmpty else { return }
    // Before the Folders, because Entries of a Folder that is gone are on the main
    // page.
    for (ids, place) in kept { try moveEntries(ids, to: place) }
    try save(changed)
  }

  /// Say what deleting these Entries and Folders at once would take away.
  public func deletion(entries: Set<Entry.ID>, folders: Set<Folder.ID>) -> Deletion {
    let folders = folders.filter { tree.existing($0) != nil }
    let entryCount = records.count { entries.contains($0.id) }
    func isInside(_ place: Folder.ID?) -> Bool { !folders.isDisjoint(with: tree.path(to: place)) }
    return Deletion(
      entryCount: entryCount, folderCount: folders.count,
      innerEntryCount: records.count {
        !entries.contains($0.id) && isInside($0.details.folder)
      },
      innerFolderCount: tree.nodes.count { !folders.contains($0.id) && isInside($0.id) })
  }

  /// Return `nodes` as the screens present them, with what is known from the
  /// Entries inside each at any depth.
  private func present(_ nodes: [FolderTree.Node]) -> [Folder] {
    guard !nodes.isEmpty else { return [] }
    var inside: [Folder.ID: [Entry.State]] = [:]
    for record in records {
      for id in tree.path(to: record.details.folder) {
        inside[id, default: []].append(record.details.state)
      }
    }
    return nodes.map { node in
      let states = inside[node.id] ?? []
      return Folder(
        id: node.id, name: node.name, entryCount: states.count,
        isEmpty: states.isEmpty && tree.folders(in: node.id).isEmpty,
        runningCount: states.count { $0 == .transcribing },
        waitingCount: states.count { $0 == .waiting },
        hasProblem: states.contains { $0 == .failed || $0 == .interrupted })
    }
  }

  /// Put the Entries `ids` in `place`, leaving those that are there already.
  private func moveEntries(_ ids: Set<Entry.ID>, to place: Folder.ID?) throws(FolderFailure) {
    let place = tree.existing(place)
    for record in records where ids.contains(record.id) {
      guard tree.existing(record.details.folder) != place else { continue }
      var details = record.details
      details.folder = place
      guard (try? folder.write(details, of: record.id)) != nil else { throw .notWritten }
      update(record.id) { $0.details = details }
    }
  }

  /// Make `changed` the Folders there are, on disk and then in memory.
  private func save(_ changed: FolderTree) throws(FolderFailure) {
    try checkFoldersCanChange()
    guard (try? folder.write(changed)) != nil else { throw .notWritten }
    tree = changed
  }

  private func checkFoldersCanChange() throws(FolderFailure) {
    guard canChangeFolders else { throw .unreadableFolders }
  }

  // MARK: - Tags

  /// Every Tag that any Entry has, in order.
  public var tags: [Tag] {
    var found: Set<Tag> = []
    for record in records { found.formUnion(record.tags) }
    return found.sorted()
  }

  /// Return the Tags whose names contain what the person has `typed` of one, or
  /// all of them if that is blank.
  public func tags(matching typed: String) -> [Tag] {
    guard let wanted = Tag(typed: typed) else { return tags }
    return tags.filter {
      $0.name.range(of: wanted.name, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
  }

  /// Return the Tag that would come into being with the name `typed`, or `nil` if
  /// that is blank or there is a Tag of that name.
  public func newTag(named typed: String) -> Tag? {
    guard let tag = Tag(typed: typed), existingTag(tag.id) == nil else { return nil }
    return tag
  }

  /// Return the Entries that have all of `tags`, wherever they are, the most
  /// recently added first.
  public func entries(with tags: Set<Tag.ID>) -> [Entry] {
    records.filter { $0.hasAll(tags) }.map(\.entry)
  }

  /// Return `picked` and every Tag that can be picked beside them and leave an
  /// Entry that has them all, in order.
  public func tags(alongside picked: Set<Tag.ID>) -> [Tag] {
    var left = picked
    for record in records where record.hasAll(picked) { left.formUnion(record.tags.map(\.id)) }
    return tags.filter { left.contains($0.id) }
  }

  /// Say whether all of the Entries `ids` have the Tag `tag`, or only some.
  public func spread(of tag: Tag.ID, over ids: Set<Entry.ID>) -> TagSpread {
    let concerned = records.filter { ids.contains($0.id) }
    let count = concerned.count { $0.has(tag) }
    return count == 0 ? .none : count == concerned.count ? .all : .some
  }

  /// Return the name of the Folder the Entry `id` is in, or `nil` if that is the
  /// main page.
  public func folderName(of id: Entry.ID) -> String? {
    record(id)?.details.folder.flatMap(tree.folder)?.name
  }

  /// Put the Tag named `name` on those of the Entries `ids` that lack it.
  ///
  /// If there is a Tag of that name it is used as it is spelled, and otherwise it
  /// comes into being. Transcriptions go on undisturbed, as they do through every
  /// change to Tags.
  public func putTag(named name: String, on ids: Set<Entry.ID>) throws(TagFailure) {
    guard let typed = Tag(typed: name) else { throw .blankName }
    let tag = existingTag(typed.id) ?? typed
    try changeTags(where: { ids.contains($0.id) && !$0.has(tag.id) }) { $0.append(tag) }
  }

  /// Take the Tag `tag` off those of the Entries `ids` that have it.
  public func takeTag(_ tag: Tag.ID, off ids: Set<Entry.ID>) throws(TagFailure) {
    try changeTags(where: { ids.contains($0.id) && $0.has(tag) }) { tags in
      tags.removeAll { $0.id == tag }
    }
  }

  /// Give the Tag `id` the name `name`, without the spaces and line breaks around
  /// it, on every Entry that has it, and return the Tag it is then, or `nil` if
  /// there was no such Tag.
  ///
  /// With `joining`, a Tag that has the name already becomes one with it, under
  /// the spelling that one has.
  ///
  /// - Throws: `nameTaken` when there is such a Tag and `joining` is false, and
  ///   nothing has changed. After `notWritten` both names may be in use.
  @discardableResult
  public func renameTag(
    _ id: Tag.ID, to name: String, joining: Bool = false
  ) throws(TagFailure) -> Tag? {
    guard var renamed = Tag(typed: name) else { throw .blankName }
    guard existingTag(id) != nil else { return nil }
    if renamed.id != id, let other = existingTag(renamed.id) {
      guard joining else { throw .nameTaken(other) }
      renamed = other
    }
    let tag = renamed
    // Even where the name looks the same, since `unifyTags()` may have made it so
    // in memory alone.
    try changeTags(where: { $0.has(id) }) { tags in
      tags.removeAll { $0.id == id || $0.id == tag.id }
      tags.append(tag)
    }
    return tag
  }

  /// Take the Tag `id` off every Entry, which are otherwise left as they are.
  public func removeTag(_ id: Tag.ID) throws(TagFailure) {
    try takeTag(id, off: Set(records.map(\.id)))
  }

  private func existingTag(_ id: Tag.ID) -> Tag? {
    for record in records {
      if let tag = record.tags.first(where: { $0.id == id }) { return tag }
    }
    return nil
  }

  /// Change the Tags of every Entry that is `concerned`, on disk and then in
  /// memory, one Entry after another until one cannot be written.
  private func changeTags(
    where concerned: (Record) -> Bool, _ change: (inout [Tag]) -> Void
  ) throws(TagFailure) {
    for record in records where concerned(record) {
      var details = record.details
      var tags = record.tags
      change(&tags)
      details.tags = tags.sorted()
      guard (try? folder.write(details, of: record.id)) != nil else {
        unifyTags()
        throw .notWritten
      }
      update(record.id) { $0.details = details }
    }
  }

  /// See to it that each Tag has one spelling, the one on the most recent Entry
  /// that has it, and that the Tags of every Entry are in order.
  ///
  /// Only a change of capitals that was cut short leaves two spellings. They stay
  /// on disk, where renaming the Tag again puts them right.
  private func unifyTags() {
    var spellings: [Tag.ID: Tag] = [:]
    for index in records.indices {
      guard let tags = records[index].details.tags else { continue }
      for tag in tags where spellings[tag.id] == nil { spellings[tag.id] = tag }
      records[index].details.tags = tags.compactMap { spellings[$0.id] }.sorted()
    }
  }

  // MARK: - Searching

  /// Whether a search is on, even if it has yet to find out anything.
  public var isSearching: Bool { words != nil }

  /// What the search that is on has found, or `nil` while there is no search or
  /// the first one is still going.
  ///
  /// While the person types on, this stays what was found for the words before,
  /// until the search for the new ones is done. It follows every change to the
  /// Library meanwhile.
  public var searchResults: SearchResults? {
    guard let completed else { return nil }
    var found = records(inside: searchedPlace).compactMap { record -> FoundEntry? in
      guard record.hasAll(searchedTags) else { return nil }
      let finding = completed.findings[record.id]
      let name = record.details.name
      // Only an Entry added or renamed since is left to look at here.
      let nameRanges =
        finding?.name == name
        ? finding?.nameRanges ?? [] : completed.words.ranges(in: name)
      let (spoken, written) = (finding?.spoken, finding?.written)
      guard !nameRanges.isEmpty || spoken != nil || written != nil else { return nil }
      return FoundEntry(
        entry: record.entry, nameRanges: nameRanges, spoken: spoken, written: written,
        folder: tree.existing(record.details.folder))
    }
    if Set(found.map(\.folder)).count > 1 {
      for index in found.indices {
        found[index].folderName = found[index].folder.flatMap(tree.folder)?.name
      }
    }
    return SearchResults(words: completed.words, entries: found)
  }

  /// Search the names, the Transcripts and the Summaries of all Entries inside `place`, at any
  /// depth, that have all of `tags`, for what was `typed`, in place of anything
  /// searched for before, or end the search if that holds nothing to search for.
  ///
  /// It returns at once, and `searchResults` changes when the search is done.
  /// What was read stays in memory until the search ends.
  public func search(
    for typed: String, in place: Folder.ID? = nil, with tags: Set<Tag.ID> = []
  ) {
    guard let words = SearchWords(typed) else { return endSearch() }
    // Entries without the Tags are looked at too and only left out of the
    // results, which can then follow the Tags without another search.
    searchedTags = tags
    guard words != self.words || place != searchedPlace else { return }
    // What was found elsewhere says nothing about this place.
    if place != searchedPlace { completed = nil }
    self.words = words
    searchedPlace = place
    searchEntries()
  }

  private func endSearch() {
    lookup?.cancel()
    lookup = nil
    searcher = nil
    words = nil
    searchedPlace = nil
    searchedTags = []
    completed = nil
  }

  /// Look for the words in every Entry that is in the searched place by now, if a
  /// search is on.
  private func searchEntries() {
    guard let words else { return }
    let searcher = searcher ?? EntrySearcher(folder: folder, model: model)
    self.searcher = searcher
    let entries = records(inside: searchedPlace).map(\.entry)
    let revisions = summaryRevisions
    lookup?.cancel()
    lookup = Task {
      let findings = await searcher.find(words, in: entries, revisions: revisions)
      // Cancelled when another search took its place, whose answer counts.
      guard !Task.isCancelled, let findings else { return }
      completed = (words, findings)
    }
  }

  // MARK: - Adding

  /// Add `recording` once every addition asked for before has ended.
  private func addInTurn(
    _ recording: URL, to place: Folder.ID?, transcript: Transcript?,
    options: TranscriptionOptions
  ) async -> Addition {
    // One at a time, or the same file added twice in quick succession would
    // find no Entry of its own either time.
    let previous = lastAddition
    let addition = Task {
      _ = await previous?.value
      return await withAccess(to: recording) {
        await makeEntry(of: recording, in: place, transcript: transcript, options: options)
      }
    }
    lastAddition = addition
    return await addition.value
  }

  /// Carry out one addition, while no other is running. The Entry is finished
  /// if it comes with a `transcript`, and otherwise goes to the end of the queue.
  private func makeEntry(
    of recording: URL, in place: Folder.ID?, transcript: Transcript?,
    options: TranscriptionOptions
  ) async -> Addition {
    do {
      let digest = try await folder.digest(of: recording)
      if let existing = record(holding: digest) {
        return .alreadySaved(existing.entry)
      }
      let length: TimeInterval?
      do {
        length = try await folder.length(of: recording)
      } catch {
        return .failed(.unreadableRecording)
      }

      let record = Record(
        id: UUID(),
        details: EntryDetails(
          name: Entry.firstName(for: recording), dateAdded: Date(),
          audioDigest: digest,
          // The extension is kept because it helps the system tell the format.
          audioFile: "audio.\(recording.pathExtension)",
          state: transcript == nil ? .waiting : .finished,
          turn: transcript == nil ? (turns.max() ?? 0) + 1 : nil,
          includesTimestamps: options.includesTimestamps,
          folder: tree.existing(place),
          length: length, openingLine: transcript?.openingLine))
      try await folder.add(
        recording, as: record.id, details: record.details, transcript: transcript, by: model)

      records.append(record)
      records.sort(by: Self.isNewer)
      if record.entry.isUnderway {
        joinLine()
      } else {
        searchEntries()
      }
      return .added(record.entry)
    } catch {
      return .failed(.notSaved)
    }
  }

  /// Run `work`, which reads `recording`, with permission to do so. A Recording
  /// picked from Files lives outside the app's sandbox and cannot be read
  /// without it.
  private func withAccess<Outcome>(
    to recording: URL, _ work: () async -> Outcome
  ) async -> Outcome {
    let isScoped = recording.startAccessingSecurityScopedResource()
    defer {
      if isScoped { recording.stopAccessingSecurityScopedResource() }
    }
    return await work()
  }

  // MARK: - The queue

  /// The turns of the Entries that are waiting, by which their order outlasts the
  /// app. They follow what is asked of the Line: the lowest for the next place in
  /// it, the highest for its end.
  private var turns: [Int] { records.compactMap(\.details.turn) }

  /// Put every waiting Entry that is not in the Line at its end, by turn.
  ///
  /// Besides one just added, those are the ones the app was closed on, and the ones
  /// left when the speech model could not be loaded.
  private func joinLine() {
    let left = records.filter { $0.details.state == .waiting && transcriptions[$0.id] == nil }
      .sorted { ($0.details.turn ?? 0) < ($1.details.turn ?? 0) }
    for record in left { joinLine(with: record.id, .atEnd) }
  }

  /// Ask the Line to transcribe the Entry `id`, and keep the Entry up to date with
  /// what comes of it.
  private func joinLine(with id: UUID, _ position: LinePosition) {
    guard let record = record(id) else { return }
    let transcription = line.transcribe(
      folder.audio(of: id, details: record.details), position, for: .screen)
    transcriptions[id] = transcription
    transcription.onStart = { self.started(id) }
    transcription.onEnd = { self.ended(id, as: $0) }
    Task {
      // The last update may be read after the Entry has moved on.
      for await latest in transcription.updates where transcriptions[id] === transcription {
        update(id) {
          $0.progress = latest.fraction
          $0.liveText = latest.text
        }
      }
    }
  }

  /// Record that the turn of the Entry `id` has come.
  private func started(_ id: UUID) {
    // If even this cannot be written, neither can the Transcript be, and a
    // crash would go unnoticed at the next launch.
    guard !move(id, to: .transcribing) else { return }
    transcriptions[id]?.cancel()
    move(id, to: .failed)
  }

  /// Record how the Transcription of the Entry `id` ended, which changes nothing if
  /// that is because the Entry was deleted.
  private func ended(_ id: UUID, as ending: TranscriptionEnding) {
    transcriptions[id] = nil
    switch ending {
    case .finished(let transcript):
      do {
        try folder.write(transcript, by: model, of: id)
        update(id) { $0.details.openingLine = transcript.openingLine }
        move(id, to: .finished)
        searchEntries()
      } catch {
        move(id, to: .failed)
      }
    case .cancelled: move(id, to: .cancelled)
    case .failed(.interrupted): move(id, to: .interrupted)
    // It stays waiting, and keeps its turn.
    case .failed(.modelUnavailable): break
    case .failed: move(id, to: .failed)
    }
  }

  // MARK: - Entries of earlier versions

  /// Find out the length and the opening line of every Entry that lacks one, as those
  /// saved before they were kept do, and keep them with it.
  ///
  /// The Entries can be shown meanwhile. One after another is looked at, the most
  /// recently added first, and what takes long is done away from the main actor. What
  /// cannot be read now is looked for again the next time the Library is opened, since
  /// the file may only have been out of reach.
  private func completeEntries() {
    let incomplete = records.filter(\.isIncomplete).map(\.id)
    guard !incomplete.isEmpty else { return }
    // A Library that is let go of meanwhile must not write any more.
    Task(priority: .utility) { [weak self, folder, model] in
      for id in incomplete {
        guard let details = self?.record(id)?.details else { continue }
        var length: TimeInterval?
        if details.length == nil {
          length = try? await folder.length(of: folder.audio(of: id, details: details))
        }
        var openingLine: String?
        if details.state == .finished, details.openingLine == nil {
          openingLine = await folder.openingLine(of: id, preferring: model)
        }
        self?.complete(id, length: length, openingLine: openingLine)
      }
    }
  }

  /// Keep what was found out about the Entry `id`, unless it was deleted meanwhile or
  /// has it by now. It is shown even if it cannot be written to disk, since it can be
  /// found out again.
  private func complete(_ id: UUID, length: TimeInterval?, openingLine: String?) {
    guard length != nil || openingLine != nil else { return }
    update(id) {
      $0.details.length = $0.details.length ?? length
      $0.details.openingLine = $0.details.openingLine ?? openingLine
    }
    guard let record = record(id) else { return }
    try? folder.write(record.details, of: id)
  }

  // MARK: - Records

  /// Put the Entry `id` in `state`, giving it a `turn` if it is to wait, and
  /// return whether that could be written to disk.
  @discardableResult
  private func move(_ id: UUID, to state: Entry.State, turn: Int? = nil) -> Bool {
    update(id) {
      $0.details.state = state
      $0.details.turn = turn
      $0.progress = 0
      $0.liveText = LiveText()
    }
    guard let record = record(id) else { return false }
    return (try? folder.write(record.details, of: id)) != nil
  }

  /// Return the Entries in `place` and in every Folder inside it.
  private func records(inside place: Folder.ID?) -> [Record] {
    guard let place = tree.existing(place) else { return records }
    return records.filter { tree.path(to: $0.details.folder).contains(place) }
  }

  private func record(_ id: UUID) -> Record? {
    records.first { $0.id == id }
  }

  private func record(holding digest: String) -> Record? {
    records.first { $0.details.audioDigest == digest }
  }

  /// Change the Entry `id` in memory alone.
  private func update(_ id: UUID, _ change: (inout Record) -> Void) {
    guard let index = records.firstIndex(where: { $0.id == id }) else { return }
    change(&records[index])
  }

  /// Order the Entries for the list, the same way after every launch.
  private static func isNewer(_ one: Record, than other: Record) -> Bool {
    (one.details.dateAdded, one.id.uuidString) > (other.details.dateAdded, other.id.uuidString)
  }
}
