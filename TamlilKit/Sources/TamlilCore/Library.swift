import Foundation
import Observation

/// Keep the Recordings a person adds, transcribe them one after another, hold
/// on to their Transcripts, and keep them sorted into the person's Folders and
/// under their Tags.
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
public final class Library<R: Recognizer & Sendable>: RecordingKeeper {
  /// One Entry as the Library holds it.
  private typealias Record = RecordingStore<R, EntryDetails>.Record

  /// Every Entry, the most recently added first.
  public var entries: [Entry] { records.map(\.entry) }

  /// Whether it holds nothing at all, neither an Entry nor a Folder nor a Tag.
  public var isEmpty: Bool {
    records.isEmpty && tree.folders(in: nil).isEmpty && tags.isEmpty
  }

  /// Whether any Entry is waiting or being transcribed, or having its Speakers detected.
  public var isUnderway: Bool { records.contains(where: \.isUnderway) }

  /// How many pieces of work are ahead of the Transcription of a Recording that goes to the end
  /// of the Line: whatever is in it, for an Entry, an Unsaved Recording or a shortcut, and the
  /// Recordings that are waiting for want of a speech model.
  public var aheadCount: Int {
    store.line.underwayCount + store.order.outsideLineCount()
  }

  /// The Entries, kept in the order of `entries`.
  private var records: [Record] { store.records }

  private let store: RecordingStore<R, EntryDetails>

  /// The Unsaved Recordings that were opened beside it, for the same audio to be held once.
  @ObservationIgnored private weak var unsaved: RecordingStore<R, UnsavedDetails>?

  private var tree: FolderTree

  /// Whether the Folders on disk were understood. If not, they are left as they
  /// are, and none is shown or made.
  @ObservationIgnored private let canChangeFolders: Bool

  /// The Tags there are, which are all that any Recording has, and maybe more.
  private var tagList: TagList

  /// Whether the Tags on disk were understood, so that words can be kept with them. If not, they
  /// are left as they are, and there are only those that the Recordings name.
  public let canKeepWords: Bool

  /// The words of Tags that are in the Line to be written in Hebrew letters.
  @ObservationIgnored private var linesInLine: Set<String> = []

  @ObservationIgnored private let folder: LibraryFolder

  /// The addition or the arrival asked for last, which the next one waits for.
  @ObservationIgnored private var lastAddition: Task<Void, Never>?

  /// The words being searched for, while a search is on.
  private var words: SearchWords?

  /// The Folder that is searched, or `nil` for the whole Library.
  private var searchedPlace: Folder.ID?

  /// The Tags that what is found has to have.
  private var searchedTags: Set<Tag.ID> = []

  /// What the last search to be done found out about each Entry, and the words
  /// it was for, which are the ones before `words` while those are looked for.
  private var completed: (words: SearchWords, findings: [Entry.ID: Finding])?

  /// What does the searching while a search is on, and holds the texts it has read.
  @ObservationIgnored private var searcher: EntrySearcher?

  /// The look through the Entries that was begun last.
  @ObservationIgnored private var lookup: Task<Void, Never>?

  /// Open the Library kept in `directory`.
  ///
  /// The Entries that were waiting when it was last closed go on once `UnsavedRecordings` is
  /// opened beside it, since some of those may have an earlier turn.
  ///
  /// Its Entries are transcribed through `line`, and stay waiting if the speech
  /// model cannot be loaded. `player` is what the Entries are played by, and is
  /// stopped before the audio of the one it plays is deleted. `writer` is asked
  /// for what writes a Summary each time one is, and none is made while there is nothing.
  public init(
    directory: URL, line: Line<R>, player: Player? = nil,
    writer: @escaping @MainActor () -> (any SummaryWriter)? = { nil }
  ) {
    let folder = LibraryFolder(directory: directory)
    self.folder = folder

    let savedTree = try? folder.readFolders()
    canChangeFolders = savedTree != nil
    tree = savedTree ?? FolderTree()

    let savedTags = try? folder.readTags()
    canKeepWords = savedTags != nil
    tagList = savedTags ?? TagList()

    store = RecordingStore(
      files: folder.entries, line: line, player: player, writer: writer,
      order: Turns(), playable: { .entry($0) })
    adoptTags()
    store.words = { [weak self] in self?.helpfulWords(for: $0) ?? [] }
    store.onNewText = { [weak self] in self?.searchEntries() }
    completeEntries()
  }

  /// Find out what a person wants to know of `recording` before they add it: its length,
  /// its size, and whether the Library holds the same audio already, perhaps under another
  /// name. A file that only an Unsaved Recording holds can still be added, and
  /// `hasTranscript(of:)` and `aheadCount(of:)` say what that comes to.
  ///
  /// This saves nothing. An Entry still being added is waited for and counts. The file may
  /// be one the person picked from outside the app's sandbox.
  ///
  /// - Throws: What adding it would fail with, as far as that can be told by now.
  public func examine(_ recording: URL) async throws(AdditionFailure) -> ExaminedFile {
    await lastAddition?.value
    let outcome: Result<ExaminedFile, AdditionFailure> = await withAccess(to: recording) {
      guard let digest = try? await store.files.digest(of: recording) else {
        return .failure(.notSaved)
      }
      let size = await store.files.size(of: recording)
      do {
        let length = try await store.files.length(of: recording)
        return .success(
          ExaminedFile(
            length: length, size: size, existing: record(holding: digest)?.entry, digest: digest))
      } catch {
        // Adding one that is there already would not get as far as opening it.
        let existing = record(holding: digest)?.entry
        let shared = unsavedRecord(holding: digest)
        guard existing != nil || shared != nil else { return .failure(.unreadableRecording) }
        return .success(
          ExaminedFile(
            length: shared?.details.length, size: size, existing: existing, digest: digest))
      }
    }
    return try outcome.get()
  }

  /// Whether there is a Transcript of `file` by now, which an Unsaved Recording has, so that
  /// adding the file only saves that.
  public func hasTranscript(of file: ExaminedFile) -> Bool {
    unsavedRecord(holding: file.digest)?.details.state == .finished
  }

  /// How many pieces of work would be ahead of the Transcription of `file` if it was added now.
  ///
  /// An Unsaved Recording of the same audio that is waiting or running keeps its place, so only
  /// what is before it counts, and nothing does once it has its Transcript.
  public func aheadCount(of file: ExaminedFile) -> Int {
    guard let unsaved, let record = unsavedRecord(holding: file.digest) else { return aheadCount }
    return switch record.details.state {
    case .finished: 0
    case .waiting, .transcribing: unsaved.aheadCount(of: record.id)
    case .notStarted, .failed, .cancelled, .interrupted: aheadCount
    }
  }

  /// Save a copy of `recording` as a new Entry in `place` with these `options`
  /// and `tags`, and put it at the end of the Line, unless the Library already holds the
  /// same audio, wherever that is.
  ///
  /// If an Unsaved Recording holds the same audio, that becomes the Entry instead, as when it is
  /// saved, but in `place`, with these `options`, with `tags` beside those it has, and under
  /// the name of this file, which is the one the person has just seen. One that is not started
  /// or ended without a Transcript goes to the end of the Line, since adding a file asks for its
  /// Transcription.
  ///
  /// If `place` is deleted before the copy is made, the Entry is on the main
  /// page.
  ///
  /// It returns once the copy is made, without waiting for the Transcription.
  /// The file may be one the person picked from outside the app's sandbox.
  public func add(
    _ recording: URL, to place: Folder.ID? = nil, options: TranscriptionOptions,
    tags: Set<Tag.ID> = []
  ) async -> Addition {
    // Any of them may be renamed or removed before the copy is made.
    let tags = tags.compactMap { tagList[$0]?.lastingID }
    return await inTurn {
      await self.withAccess(to: recording) {
        await self.makeEntry(of: recording, in: place, options: options, tags: tags)
      }
    }.value
  }

  /// Stop the Transcription of the Entry `id`, or skip its turn if it is still
  /// waiting. If its text is there and its Speakers are being detected, or are
  /// waiting for that, only that stops. Any other Entry is left as it is.
  public func cancel(_ id: Entry.ID) { store.cancel(id) }

  public func start(_ id: Entry.ID, options: TranscriptionOptions, tags: Set<Tag.ID>) {
    store.start(id, options: options, tags: existingTags(tags))
  }

  /// Transcribe the Entry `id` again from its saved audio, next in turn, if its
  /// Transcription ended without a Transcript.
  public func tryAgain(_ id: Entry.ID) { store.tryAgain(id) }

  /// Detect the Speakers of the Entry `id`, which has its Transcript, at the end of the Line, for
  /// there to be `limit` of them at most, or as many as are found if it is `nil` or not one of
  /// `Labelling.speakerLimits`. Nothing happens unless `Entry.canDetectSpeakers`.
  ///
  /// A Transcript without the times of its words is no use for that, so the saved audio is
  /// transcribed again first, in the same turn. The Transcript stays until the new one is saved,
  /// and for good if there is none.
  ///
  /// Call it from the foreground, for it to go on in the background.
  public func detectSpeakers(of id: Entry.ID, atMost limit: Int?) {
    guard record(id)?.entry.canDetectSpeakers == true else { return }
    store.detectSpeakers(of: id, atMost: limit)
  }

  /// Detect the Speakers of the Entry `id` as `detectSpeakers(of:atMost:)` does, with the number
  /// that was chosen for it before, if any. It is for trying again.
  public func detectSpeakers(of id: Entry.ID) {
    detectSpeakers(of: id, atMost: record(id)?.details.options.speakerLimit)
  }

  /// Detect the Speakers of the Entry `id` again, at the end of the Line, for there to be `limit`
  /// of them at most, one of `Labelling.speakerLimits`.
  ///
  /// It is for a Labelling from before it was kept what each voice sounds like, whose number can't
  /// be changed otherwise. That one stays until the new one is saved, and for good if there is
  /// none. Then the names go to whoever says most of the same, and the Merges are gone. If it does
  /// not come about, `detectSpeakers(of:)` tries again with the same number.
  ///
  /// Nothing happens unless `Entry.canDetectSpeakersAgain`, or if there is no such Labelling. Call
  /// it from the foreground, for it to go on in the background.
  public func detectSpeakersAgain(of id: Entry.ID, atMost limit: Int) {
    guard Labelling.speakerLimits.contains(limit),
      record(id)?.entry.canDetectSpeakersAgain == true,
      store.labelling(of: id)?.canLimitSpeakers == false
    else { return }
    store.detectSpeakers(of: id, atMost: limit)
  }

  /// Give the Entry `id` the name `name`, without any space or line breaks
  /// around it, and return whether that was saved.
  ///
  /// Nothing else about the Entry changes, and a Transcription that is waiting
  /// or running goes on. When this returns false the Entry keeps the name it
  /// had: the new one could not be written to disk, or was blank.
  public func rename(_ id: Entry.ID, to name: String) -> Bool {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, record(id) != nil else { return false }
    return (try? store.change(id) { $0.name = name }) != nil
  }

  /// Remove the Entry `id` for good, with its audio, its Transcripts and its
  /// Summary, stopping its Transcription or skipping its turn if it is underway,
  /// stopping its Summary if one is being made, and stopping it if it is playing.
  ///
  /// The same audio can then be added again as a new Entry.
  ///
  /// - Throws: When the files cannot be removed. The Entry is then left as it
  ///   was, and so is its Transcription. If it was playing it is paused.
  public func delete(_ id: Entry.ID) throws { try store.remove(id) }

  /// Show the Transcript of the Entry `id` with or without timestamps from now
  /// on, which leaves the Transcript itself as it is.
  ///
  /// The choice holds until the app is closed even if it cannot be written to
  /// disk, since what is at stake is only how the text looks.
  public func includeTimestamps(_ included: Bool, in id: Entry.ID) {
    store.includeTimestamps(included, in: id)
  }

  /// Show the Transcript of the Entry `id` with or without its Speakers from now on, as
  /// `includeTimestamps(_:in:)` does with timestamps. The Labelling stays.
  public func includeSpeakers(_ included: Bool, in id: Entry.ID) {
    store.includeSpeakers(included, in: id)
  }

  /// Read the Labelling of the Transcript of the Entry `id`, or return `nil` if its Speakers were
  /// not detected.
  public func labelling(of id: Entry.ID) -> Labelling? { store.labelling(of: id) }

  @discardableResult
  public func nameSpeaker(
    _ voice: Int, as name: String, in labelling: Labelling, of id: Entry.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.name(voice, name) }
  }

  @discardableResult
  public func mergeSpeakers(
    _ one: Speaker, _ other: Speaker, in labelling: Labelling, of id: Entry.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.merge(one, with: other) }
  }

  @discardableResult
  public func separateSpeaker(
    _ voice: Int, in labelling: Labelling, of id: Entry.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.separate(voice) }
  }

  @discardableResult
  public func limitSpeakers(
    to limit: Int?, in labelling: Labelling, of id: Entry.ID
  ) throws -> Labelling? {
    try store.change(labelling, of: id) { $0.limitSpeakers(to: limit) }
  }

  /// Read the Transcript of the Entry `id`, or return `nil` if it has none that
  /// can be read.
  public func transcript(of id: Entry.ID) -> Transcript? { store.transcript(of: id) }

  public func versions(of id: Entry.ID) -> [TranscriptVersion] { store.files.versions(of: id) }

  public func show(_ model: ModelID, in id: Entry.ID) { store.show(model, in: id) }

  public func transcribe(_ id: Entry.ID, with model: ModelID) {
    store.transcribe(id, with: model)
  }

  public func cancelAnotherTranscription(of id: Entry.ID) {
    store.cancelAnotherTranscription(of: id)
  }

  /// Return where the audio of the Entry `id` is, for it to be played, whatever
  /// the state of its Transcription, or `nil` if there is no such Entry.
  public func audio(of id: Entry.ID) -> URL? { store.audio(of: id) }

  // MARK: - Summaries

  /// Read the Summary of the Entry `id`, or return `nil` if it has none that can be read.
  public func summary(of id: Entry.ID) -> Summary? { store.files.summary(of: id) }

  /// Make a Summary of the Entry `id` from its Transcript, helped by what the person wrote
  /// of the Recording in `description`, if anything.
  ///
  /// While its Speakers are shown, each line is read with the name or the number of its Speaker as
  /// it is now. Naming or merging them later leaves the Summary as it is.
  ///
  /// It goes to the end of the Line, and this returns at once. `Entry.summaryStage` tells
  /// how far it is. Call it from the foreground, for it to go on in the background. Nothing
  /// happens if there is no speech to summarize or nothing to write with, or if a Summary of
  /// the Entry is being made already.
  public func summarize(_ id: Entry.ID, description: String?) {
    store.summarize(id, description: description)
  }

  /// Stop making the Summary of the Entry `id`, or skip its turn if it is still waiting.
  /// The Entry is then as it was before.
  public func cancelSummary(_ id: Entry.ID) { store.cancelSummary(id) }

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
    var inside: [Folder.ID: [Record]] = [:]
    for record in records {
      for id in tree.path(to: record.details.folder) {
        inside[id, default: []].append(record)
      }
    }
    return nodes.map { node in
      let records = inside[node.id] ?? []
      let states = records.map(\.details.state)
      return Folder(
        id: node.id, name: node.name, entryCount: states.count,
        isEmpty: states.isEmpty && tree.folders(in: node.id).isEmpty,
        runningCount: records.count(where: \.isRunning),
        waitingCount: records.count(where: \.isWaiting),
        hasProblem: states.contains { $0 == .failed || $0 == .interrupted })
    }
  }

  /// Put the Entries `ids` in `place`, leaving those that are there already.
  private func moveEntries(_ ids: Set<Entry.ID>, to place: Folder.ID?) throws(FolderFailure) {
    let place = tree.existing(place)
    for record in records where ids.contains(record.id) {
      guard tree.existing(record.details.folder) != place else { continue }
      guard (try? store.change(record.id) { $0.folder = place }) != nil else { throw .notWritten }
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

  /// Every Tag there is, whether or not anything has it, in order.
  public var tags: [Tag] { tagList.items.map(\.tag) }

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
    guard let tag = Tag(typed: typed), tagList[tag.id] == nil else { return nil }
    return tag
  }

  /// Return the Entries that have all of `tags`, wherever they are, the most
  /// recently added first.
  public func entries(with tags: Set<Tag.ID>) -> [Entry] {
    records.filter { $0.hasAll(tags) }.map(\.entry)
  }

  /// Return every Tag if none is `picked`. Otherwise return those and every Tag that can be picked
  /// beside them and leave an Entry that has them all, in order.
  public func tags(alongside picked: Set<Tag.ID>) -> [Tag] {
    guard !picked.isEmpty else { return tags }
    var left = picked
    for record in records where record.hasAll(picked) { left.formUnion(record.tags.map(\.id)) }
    return tags.filter { left.contains($0.id) }
  }

  /// Say whether all of the Recordings `ids`, saved or not, have the Tag `tag`, or only some.
  public func spread(of tag: Tag.ID, over ids: Set<UUID>) -> TagSpread {
    let concerned = ids.compactMap { tags(on: $0) }
    let count = concerned.count { $0.contains { $0.id == tag } }
    return count == 0 ? .none : count == concerned.count ? .all : .some
  }

  /// Return the name of the Folder the Entry `id` is in, or `nil` if that is the
  /// main page.
  public func folderName(of id: Entry.ID) -> String? {
    record(id)?.details.folder.flatMap(tree.folder)?.name
  }

  /// Return the words of the Tag `id`, in the order in which they were typed.
  public func words(of id: Tag.ID) -> [String] { tagList[id]?.words ?? [] }

  /// Return how the words of the Tag `id` that are in English letters are written in Hebrew ones, by
  /// the word they belong to. One that is missing has yet to be written so.
  public func spellings(of id: Tag.ID) -> [String: [String]] { tagList[id]?.spellings ?? [:] }

  /// Return all that the Tag `id` helps a Transcription with: its words, and how those in English
  /// letters are written in Hebrew ones.
  public func helpfulWords(of id: Tag.ID) -> [String] { tagList[id]?.helpfulWords ?? [] }

  /// Return what a shortcut knows the Tag `id` by, which stays the same when it is renamed, or
  /// `nil` if there is no such Tag.
  public func lastingID(of id: Tag.ID) -> UUID? { tagList[id]?.lastingID }

  /// Return the Tag that a shortcut knows by `lastingID`, or `nil` if it was removed.
  public func tag(withLastingID lastingID: UUID) -> Tag? {
    tagList.tag(withLastingID: lastingID)
  }

  /// What the person is told before the Tag `id` is removed.
  public func removalText(of id: Tag.ID) -> String {
    let having = (records.map(\.tags) + (unsaved?.records.map(\.tags) ?? []))
      .count { tags in tags.contains { $0.id == id } }
    let kept = "No recording is deleted."
    let effect =
      having == 0 ? kept : "It will be taken off \(recordingCountText(having)). \(kept)"
    return switch words(of: id).count {
    case 0: effect
    case 1: "\(effect) Its word is deleted too."
    case let count: "\(effect) Its \(count) words are deleted too."
    }
  }

  /// Make a Tag named `name`, which nothing has yet, with the words in what was `typed` for them,
  /// one on each line, and return it.
  ///
  /// - Throws: `nameTaken` when there is a Tag of that name. Nothing is made after any failure.
  @discardableResult
  public func makeTag(named name: String, words typed: String = "") throws(TagFailure) -> Tag {
    guard let tag = Tag(typed: name) else { throw .blankName }
    if let other = tagList[tag.id]?.tag { throw .nameTaken(other) }
    let words = TagWords.list(in: typed)
    guard words.isEmpty || canKeepWords else { throw .unreadableTags }
    var changed = tagList
    changed[tag.id] = TagList.Item(tag: tag, words: words)
    try save(changed)
    spellWords()
    return tag
  }

  /// Return the Tag named `name`, as it is spelled, or make it if there is none.
  public func tag(named name: String) throws(TagFailure) -> Tag {
    if let typed = Tag(typed: name), let existing = tagList[typed.id]?.tag { return existing }
    return try makeTag(named: name)
  }

  /// Give the Tag `id` the words in what was `typed`, one on each line, in place of those it has.
  ///
  /// `spellings` has what was typed in place of the spellings of some words, one on each line.
  /// Those are not written again, and neither are those of any word that stays.
  ///
  /// They help every Transcription that begins from now on, and leave the others as they are.
  public func setWords(
    _ typed: String, of id: Tag.ID, spellings: [String: String] = [:]
  ) throws(TagFailure) {
    guard canKeepWords else { throw .unreadableTags }
    var changed = tagList
    changed[id]?.set(
      TagWords.list(in: typed), changing: spellings.mapValues { TagWords.list(in: $0) })
    try save(changed)
    spellWords()
  }

  /// Have every word of a Tag that is in English letters written in Hebrew ones, by its sound,
  /// unless it was before. Each takes its turn behind all other work in the Line.
  ///
  /// Nothing happens while there is nothing to write with. So call it when a summary model has
  /// arrived, and whenever the app comes to the foreground, for what was cut off or failed.
  public func spellWords() {
    guard canKeepWords, let writer = store.writer() else { return }
    for line in tagList.unspelled where linesInLine.insert(line).inserted {
      store.line.spell(HebrewSpelling.request(for: line), with: writer) { [weak self] result in
        self?.linesInLine.remove(line)
        if case .success(let answer) = result { self?.keep(answer, for: line) }
      }
    }
  }

  /// Save the spellings of `line` in the `answer` of the writer. A Tag that lost the line meanwhile,
  /// or was given spellings by the person, stays as it is.
  private func keep(_ answer: String, for line: String) {
    var changed = tagList
    guard changed.spell(line, as: HebrewSpelling.list(in: answer, for: line)) else { return }
    // Without room for them, they are written again the next time.
    try? save(changed)
  }

  /// Put the Tag named `name` on those of the Recordings `ids`, saved or not, that lack it.
  ///
  /// If there is a Tag of that name it is used as it is spelled, and otherwise it
  /// comes into being. Transcriptions go on undisturbed, as they do through every
  /// change to Tags, and one that is waiting is helped by the words of its Tags.
  public func putTag(named name: String, on ids: Set<UUID>) throws(TagFailure) {
    let tag = try self.tag(named: name)
    try changeTags(where: { id, tags in ids.contains(id) && !tags.contains { $0.id == tag.id } }) {
      $0.append(tag)
    }
  }

  /// Take the Tag `tag` off those of the Recordings `ids`, saved or not, that have it. The Tag
  /// stays, even if nothing has it any more.
  public func takeTag(_ tag: Tag.ID, off ids: Set<UUID>) throws(TagFailure) {
    try changeTags(where: { id, tags in ids.contains(id) && tags.contains { $0.id == tag } }) {
      $0.removeAll { $0.id == tag }
    }
  }

  /// Give the Tag `id` the name `name`, without the spaces and line breaks around
  /// it, on every Recording that has it, and return the Tag it is then, or `nil` if
  /// there was no such Tag. It keeps its words.
  ///
  /// With `joining`, a Tag that has the name already becomes one with it, under
  /// the spelling that one has, with the words of both.
  ///
  /// - Throws: `nameTaken` when there is such a Tag and `joining` is false, and
  ///   nothing has changed. After `notWritten` both names may be in use.
  @discardableResult
  public func renameTag(
    _ id: Tag.ID, to name: String, joining: Bool = false
  ) throws(TagFailure) -> Tag? {
    guard var renamed = Tag(typed: name) else { throw .blankName }
    guard let former = tagList[id] else { return nil }
    if renamed.id != id, let other = tagList[renamed.id]?.tag {
      guard joining else { throw .nameTaken(other) }
      renamed = other
    }
    let tag = renamed
    var changed = tagList
    changed.rename(id, to: tag)
    var both = changed
    // Until no Recording has the former name, for its words not to be lost if this is cut short.
    if tag.id != id { both[id] = former }
    try save(both)
    // Even where the name looks the same, since `adoptTags()` may have made it so
    // in memory alone.
    try changeTags(where: { _, tags in tags.contains { $0.id == id } }) { tags in
      tags.removeAll { $0.id == id || $0.id == tag.id }
      tags.append(tag)
    }
    if tag.id != id { try save(changed) }
    return tag
  }

  /// Remove the Tag `id` with its words, and take it off every Recording, which are otherwise left
  /// as they are.
  public func removeTag(_ id: Tag.ID) throws(TagFailure) {
    try changeTags(where: { _, tags in tags.contains { $0.id == id } }) {
      $0.removeAll { $0.id == id }
    }
    // Last, since any Recording that still had it would bring it back without its words.
    var changed = tagList
    changed[id] = nil
    try save(changed)
  }

  /// Return the Tags of the Recording `id`, saved or not, or `nil` if there is no such Recording.
  private func tags(on id: UUID) -> [Tag]? { record(id)?.tags ?? unsaved?.record(id)?.tags }

  /// Return the words of all Tags of the Recording `id`, which help its Transcription.
  private func helpfulWords(for id: UUID) -> [String] {
    TagWords.unique((tags(on: id) ?? []).flatMap { helpfulWords(of: $0.id) })
  }

  /// Make `changed` the Tags there are, on disk and then in memory.
  ///
  /// If those on disk were not understood they stay as they are, and this lasts until the app is
  /// closed. The names are on the Recordings all the same.
  private func save(_ changed: TagList) throws(TagFailure) {
    if canKeepWords {
      guard (try? folder.write(changed)) != nil else { throw .notWritten }
    }
    tagList = changed
  }

  /// Change the Tags of every Recording, saved or not, that is `concerned`, on disk and then in
  /// memory, one after another until one cannot be written.
  private func changeTags(
    where concerned: (UUID, [Tag]) -> Bool, _ change: (inout [Tag]) -> Void
  ) throws(TagFailure) {
    do {
      try store.changeTags(where: concerned, change)
      try unsaved?.changeTags(where: concerned, change)
    } catch {
      adoptTags()
      throw .notWritten
    }
  }

  /// See to it that every Tag that a Recording has is in the list, as in a Library from before
  /// there was one, and that each has the one spelling it has there on all of them.
  ///
  /// A change that was cut short leaves other spellings. They stay on disk, where renaming the Tag
  /// again puts them right.
  private func adoptTags() {
    var changed = tagList
    if changed.adopt(records.flatMap(\.tags) + (unsaved?.records.flatMap(\.tags) ?? [])) {
      // Without room for it, it is made again the next time.
      if canKeepWords { try? folder.write(changed) }
      tagList = changed
    }
    store.spellTags(asIn: tagList)
    unsaved?.spellTags(asIn: tagList)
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
      let spoken = finding?.spoken
      let written = nameRanges.isEmpty ? finding?.written : nil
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

  /// Search the names, the Transcripts and the Summaries of all Entries inside `place`,
  /// at any depth, that have all of `tags`, for what was `typed`, in place of anything
  /// searched for before, or end the search if that holds nothing to search for.
  ///
  /// It returns at once, and `searchResults` changes when the search is done.
  /// The texts stay in memory until the search ends.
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
    let searcher = searcher ?? EntrySearcher(files: store.files, model: store.line.model)
    self.searcher = searcher
    let entries = records(inside: searchedPlace).map(\.entry)
    let revisions = store.revisions
    lookup?.cancel()
    lookup = Task {
      let findings = await searcher.find(words, in: entries, revisions: revisions)
      // Cancelled when another search took its place, whose answer counts.
      guard !Task.isCancelled, let findings else { return }
      completed = (words, findings)
    }
  }

  // MARK: - Adding

  /// Run `addition` once every one asked for before has ended, among them the arrivals of
  /// Recordings that were shared.
  ///
  /// One at a time, or the same file added twice in quick succession would find no Entry of
  /// its own either time, and a short Recording would get its turn before a long one that was
  /// asked for first and takes longer to look at. Once asked for, it goes on to its end even
  /// if the task that did is cancelled.
  @discardableResult
  func inTurn<Outcome: Sendable>(
    _ addition: @escaping @MainActor () async -> Outcome
  ) -> Task<Outcome, Never> {
    let previous = lastAddition
    let task = Task {
      await previous?.value
      return await addition()
    }
    lastAddition = Task { _ = await task.value }
    return task
  }

  /// Carry out one addition, while no other is running. The Entry goes to the end of the
  /// Line.
  private func makeEntry(
    of recording: URL, in place: Folder.ID?, options: TranscriptionOptions, tags: [UUID]
  ) async -> Addition {
    do {
      let digest = try await store.files.digest(of: recording)
      if let existing = record(holding: digest) {
        return .alreadySaved(existing.entry)
      }
      if let shared = unsavedRecord(holding: digest) {
        return takeOver(
          shared, named: Entry.firstName(for: recording), in: place, options: options,
          tags: tags, transcribing: true)
      }
      let length: TimeInterval?
      do {
        length = try await store.files.length(of: recording)
      } catch {
        return .failed(.unreadableRecording)
      }

      let record = Record(
        id: UUID(),
        details: EntryDetails(
          name: Entry.firstName(for: recording), dateAdded: Date(),
          audioDigest: digest,
          audioFile: RecordingFiles<EntryDetails>.audioName(for: recording),
          state: .waiting, turn: store.order.last,
          includesTimestamps: options.includesTimestamps,
          folder: tree.existing(place), tags: existingTags(tags), length: length,
          detectsSpeakers: options.detectsSpeakers,
          speakerLimit: options.effectiveSpeakerLimit))
      try await store.files.add(recording, as: record.id, details: record.details)

      store.insert(record)
      let current = existingTags(tags)
      if current != record.tags {
        // One was renamed or removed while the audio was copied.
        store.changeForNow(record.id) { $0.tags = current }
      }
      store.order.joinLine()
      // The same file may have been shared under an extension with which it could not be read.
      if let unreadable = unsaved?.record(holding: digest) { try? unsaved?.remove(unreadable.id) }
      return .added(self.record(record.id)?.entry ?? record.entry)
    } catch {
      return .failed(.notSaved)
    }
  }

  /// Make the Unsaved Recording `id` an Entry on the main page, once every addition asked for
  /// before has ended, as `UnsavedRecordings.save(_:)` says.
  func saveUnsaved(_ id: UUID) async -> Addition? {
    await inTurn {
      guard let shared = self.unsaved?.record(id), shared.recording.canBeSaved else { return nil }
      return self.takeOver(
        shared, named: shared.details.name, in: nil, options: shared.details.options,
        tags: [], transcribing: false)
    }.value
  }

  /// Make `shared` an Entry of the same id in `place`, with these `options`, and with `tags`
  /// beside those it has. It is added now,
  /// and not when it arrived. Whether Speakers are detected and shown stays as it is once there is
  /// a Transcript, but a number of Speakers in the `options` still applies if they are yet to be
  /// detected.
  ///
  /// With `transcribing`, one that is not started or ended without a Transcript goes to the end
  /// of the Line, and otherwise it stays as it is. All of it is done at once, for nothing to change
  /// meanwhile in what is taken over.
  private func takeOver(
    _ shared: RecordingStore<R, UnsavedDetails>.Record, named name: String,
    in place: Folder.ID?, options: TranscriptionOptions, tags: [UUID],
    transcribing: Bool
  ) -> Addition {
    let former = shared.details
    let starts =
      transcribing && (former.state == .notStarted || former.state.canBeTriedAgain)
    let details = EntryDetails(
      name: name, dateAdded: Date(), audioDigest: former.audioDigest,
      audioFile: former.audioFile, state: starts ? .waiting : former.state,
      turn: starts ? store.order.last : former.turn,
      includesTimestamps: options.includesTimestamps, folder: tree.existing(place),
      tags: existingTags(tags + shared.tags.compactMap { lastingID(of: $0.id) }), length: former.length,
      openingLine: former.openingLine, shownModel: former.shownModel,
      detectsSpeakers: former.state == .finished
        ? former.detectsSpeakers : options.detectsSpeakers,
      includesSpeakers: former.includesSpeakers, speakers: former.speakers,
      speakerLimit: speakerLimit(for: former, startedWith: options))
    guard let unsaved, (try? store.takeOver(shared.id, from: unsaved, as: details)) != nil,
      let record = record(shared.id)
    else { return .failed(.notSaved) }
    if transcribing { store.order.joinLine() }
    searchEntries()
    return .added(record.entry)
  }

  /// Return the number of Speakers to keep with an Entry that takes the place of `former`, if it is
  /// added with these `options`.
  ///
  /// Once there is a Transcript the person is not asked for one, so a missing one is no choice of
  /// Automatic then. They may have chosen one just before the text was there.
  private func speakerLimit(
    for former: UnsavedDetails, startedWith options: TranscriptionOptions
  ) -> Int? {
    guard former.state == .finished else { return options.effectiveSpeakerLimit }
    // Nobody asked for Speakers, or they are there, with a number of their own.
    if former.speakers == nil || former.speakers == .done { return former.speakerLimit }
    return options.effectiveSpeakerLimit ?? former.speakerLimit
  }

  /// Return those of the Tags known by `lastingIDs` that there still are, by the names they have
  /// now, in order.
  private func existingTags(_ lastingIDs: [UUID]) -> [Tag] {
    Set(lastingIDs.compactMap { tagList.tag(withLastingID: $0) }).sorted()
  }

  /// Return those of the Tags `ids` that there still are, in order.
  func existingTags(_ ids: Set<Tag.ID>) -> [Tag] {
    tags.filter { ids.contains($0.id) }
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
    Task(priority: .utility) { [weak self, store] in
      for id in incomplete {
        guard let details = self?.record(id)?.details else { continue }
        var length: TimeInterval?
        if details.length == nil {
          length = try? await store.files.length(
            of: store.files.audio(of: id, details: details))
        }
        var openingLine: String?
        if details.state == .finished, details.openingLine == nil {
          openingLine = await store.files.openingLine(
            of: id, preferring: details.shownModel ?? store.line.model)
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
    store.changeForNow(id) {
      $0.length = $0.length ?? length
      $0.openingLine = $0.openingLine ?? openingLine
    }
  }

  // MARK: - Records

  /// Return the Entries in `place` and in every Folder inside it.
  private func records(inside place: Folder.ID?) -> [Record] {
    guard let place = tree.existing(place) else { return records }
    return records.filter { tree.path(to: $0.details.folder).contains(place) }
  }

  private func record(_ id: UUID) -> Record? { store.record(id) }

  /// Whether there is an Entry `id`.
  func holds(_ id: UUID) -> Bool { record(id) != nil }

  /// Open the store of the Unsaved Recordings that are kept in `files`, whose work is done by
  /// what does that of the Entries, in one order with it. From then on the Library looks for the
  /// audio of a file there too.
  func openUnsaved(
    in files: RecordingFiles<UnsavedDetails>
  ) -> RecordingStore<R, UnsavedDetails> {
    let opened = RecordingStore(
      files: files, line: store.line, player: store.player,
      writer: store.writer, order: store.order, playable: { .unsaved($0) })
    opened.words = store.words
    unsaved = opened
    adoptTags()
    return opened
  }

  /// Return the id of the Entry or the Unsaved Recording whose audio has this `digest`, if
  /// there is one.
  func holder(of digest: String) -> UUID? {
    record(holding: digest)?.id ?? unsaved?.record(holding: digest)?.id
  }

  private func record(holding digest: String) -> Record? { store.record(holding: digest) }

  /// Return the Unsaved Recording that holds the audio of a file, unless that could not be read,
  /// which leaves nothing to add.
  private func unsavedRecord(
    holding digest: String
  ) -> RecordingStore<R, UnsavedDetails>.Record? {
    unsaved?.record(holding: digest).flatMap { $0.recording.canBeSaved ? $0 : nil }
  }
}

extension RecordingStore.Record where Details == EntryDetails {
  fileprivate var entry: Entry {
    Entry(
      id: id, name: details.name, dateAdded: details.dateAdded, length: details.length,
      openingLine: openingLine, state: details.state, speakers: details.speakers,
      progress: progress, liveText: liveText, options: details.options, tags: tags,
      hasSummary: hasSummary, summaryStage: summaryStage, shownModel: details.shownModel,
      anotherTranscription: anotherTranscription,
      anotherTranscriptCount: anotherTranscriptCount)
  }

  /// Whether there is something to find out about it that is kept with every Entry now.
  fileprivate var isIncomplete: Bool {
    details.length == nil || details.state == .finished && details.openingLine == nil
  }

  fileprivate func has(_ tag: Tag.ID) -> Bool { tags.contains { $0.id == tag } }

  /// Whether it has every one of `tags`.
  fileprivate func hasAll(_ tags: Set<Tag.ID>) -> Bool { tags.allSatisfy(has) }
}
