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

    var entry: Entry {
      Entry(
        id: id, name: details.name, dateAdded: details.dateAdded, state: details.state,
        progress: progress, liveText: liveText, options: details.options, tags: tags)
    }

    var tags: [Tag] { details.tags ?? [] }

    func has(_ tag: Tag.ID) -> Bool { tags.contains { $0.id == tag } }

    /// Whether it has every one of `tags`.
    func hasAll(_ tags: Set<Tag.ID>) -> Bool { tags.allSatisfy(has) }
  }

  /// Every Entry, the most recently added first.
  public var entries: [Entry] { records.map(\.entry) }

  /// Whether any Entry is waiting or being transcribed.
  public var isUnderway: Bool { records.contains { $0.entry.isUnderway } }

  /// The Entries, kept in the order of `entries`.
  private var records: [Record]

  private var tree: FolderTree

  /// Whether the Folders on disk were understood. If not, they are left as they
  /// are, and none is shown or made.
  @ObservationIgnored private let canChangeFolders: Bool

  @ObservationIgnored private let folder: LibraryFolder
  @ObservationIgnored private let model: ModelID
  @ObservationIgnored private let transcriber: @MainActor () async throws -> Transcriber<R>

  @ObservationIgnored private let continued: ContinuedTranscriptions?

  /// The part each Entry that is underway has in the background task.
  @ObservationIgnored private var members: [UUID: ContinuedTranscriptions.Member] = [:]

  /// The task that works through the queue, while there is one to work through.
  @ObservationIgnored private var worker: Task<Void, Never>?

  /// The Transcription that is running, until it ends or is cancelled.
  @ObservationIgnored private var running: (id: UUID, task: Task<Transcript, any Error>)?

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
  /// `transcriber` is asked for the transcriber when there is something to
  /// transcribe, and may take its time, since it stands for loading the speech
  /// model: Entries wait until it answers, and stay waiting if it throws.
  /// `model` identifies the model behind it, for the Transcripts it makes.
  /// `continued` keeps the queue going while the app is in the background.
  public init(
    directory: URL, model: ModelID, continued: ContinuedTranscriptions? = nil,
    transcriber: @escaping @MainActor () async throws -> Transcriber<R>
  ) {
    self.folder = LibraryFolder(directory: directory)
    self.model = model
    self.continued = continued
    self.transcriber = transcriber

    let savedTree = try? folder.readFolders()
    canChangeFolders = savedTree != nil
    tree = savedTree ?? FolderTree()

    folder.removeLeftovers()
    records = folder.readAll().map { Record(id: $0.id, details: $0.details) }
    records.sort(by: Self.isNewer)
    unifyTags()

    // Whatever stopped the app may have been the Recording itself, so these
    // are left for the person to try again and not taken up at every launch.
    for record in records where record.details.state == .transcribing {
      move(record.id, to: .interrupted)
    }
    for record in records where record.entry.isUnderway { continueInBackground(record.id) }
    workThroughQueue()
  }

  /// Return the Entry that already holds the same audio as `recording`, perhaps
  /// under another name, or `nil` if there is none or the file cannot be read.
  ///
  /// This saves nothing, so that a person can be told before they are asked
  /// anything about the file. One still being added is waited for and counts.
  /// The file may be one the person picked from outside the app's sandbox.
  public func entry(holding recording: URL) async -> Entry? {
    _ = await lastAddition?.value
    let digest = await withAccess(to: recording) { try? await folder.digest(of: recording) }
    guard let digest else { return nil }
    return record(holding: digest)?.entry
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
  /// Nothing is transcribed, so this neither joins the queue nor asks to run in
  /// the background. The Transcript has to come from the model this Library was
  /// opened with. Once begun, the saving goes on to its end even if the task
  /// that asked for it is cancelled.
  public func save(
    _ recording: URL, with transcript: Transcript, options: TranscriptionOptions
  ) async -> Addition {
    await addInTurn(recording, to: nil, transcript: transcript, options: options)
  }

  /// Stop the Transcription of the Entry `id`, or skip its turn if it is still
  /// waiting. Any other Entry is left as it is.
  public func cancel(_ id: Entry.ID) {
    guard let record = record(id), record.entry.isUnderway else { return }
    if running?.id == id { stopRunning() }
    move(id, to: .cancelled)
  }

  /// Transcribe the Entry `id` again from its saved audio, next in turn, if its
  /// Transcription ended without a Transcript.
  public func tryAgain(_ id: Entry.ID) {
    guard let record = record(id), record.entry.canBeTriedAgain else { return }
    move(id, to: .waiting, turn: (turns.min() ?? 0) - 1)
    workThroughQueue()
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

  /// Remove the Entry `id` for good, with its audio and its Transcripts,
  /// stopping its Transcription or skipping its turn if it is underway.
  ///
  /// The same audio can then be added again as a new Entry.
  ///
  /// - Throws: When the files cannot be removed. The Entry is then left as it
  ///   was, and so is its Transcription.
  public func delete(_ id: Entry.ID) throws {
    guard record(id) != nil else { return }
    // The only step that can fail goes first. A running Transcription has no
    // chance to miss its audio, because it is stopped before anything else
    // happens on this actor.
    try folder.remove(id)
    if running?.id == id { stopRunning() }
    records.removeAll { $0.id == id }
    // Last, because the app may be suspended as soon as nothing is underway.
    leaveBackground(id, finished: false)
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
    guard tree.existing(id) != nil else { return }
    let above = tree.path(to: id).dropLast().last
    var changed = tree
    try changed.removeKeepingInner(id)
    // First, because Entries of a Folder that is gone are on the main page.
    try moveEntries(Set(entries(in: id).map(\.id)), to: above)
    try save(changed)
  }

  /// Delete the Folder `id` with every Folder and Entry inside it, the Entries as
  /// `delete(_:)` does.
  ///
  /// - Throws: `notWritten` when something could not be deleted. The Folder is
  ///   then still there, with what is left in it.
  public func deleteFolderWithContents(_ id: Folder.ID) throws(FolderFailure) {
    guard tree.existing(id) != nil else { return }
    var changed = tree
    changed.removeWithInner(id)
    do {
      for record in records(inside: id) { try delete(record.id) }
    } catch {
      throw .notWritten
    }
    try save(changed)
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
        isUnderway: states.contains { $0 == .waiting || $0 == .transcribing },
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
      let spoken = finding?.spoken
      guard !nameRanges.isEmpty || spoken != nil else { return nil }
      return FoundEntry(
        entry: record.entry, nameRanges: nameRanges, spoken: spoken,
        folder: tree.existing(record.details.folder))
    }
    if Set(found.map(\.folder)).count > 1 {
      for index in found.indices {
        found[index].folderName = found[index].folder.flatMap(tree.folder)?.name
      }
    }
    return SearchResults(words: completed.words, entries: found)
  }

  /// Search the names and the Transcripts of all Entries inside `place`, at any
  /// depth, that have all of `tags`, for what was `typed`, in place of anything
  /// searched for before, or end the search if that holds nothing to search for.
  ///
  /// It returns at once, and `searchResults` changes when the search is done.
  /// The Transcripts stay in memory until the search ends.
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
    lookup?.cancel()
    lookup = Task {
      let findings = await searcher.find(words, in: entries)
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
      guard await opensAsAudio(recording) else { return .failed(.unreadableRecording) }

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
          folder: tree.existing(place)))
      try await folder.add(
        recording, as: record.id, details: record.details, transcript: transcript, by: model)

      records.append(record)
      records.sort(by: Self.isNewer)
      if record.entry.isUnderway {
        continueInBackground(record.id)
        workThroughQueue()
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

  /// Say whether `recording` can be opened the way a Transcription opens it,
  /// finding out away from the main actor.
  private nonisolated func opensAsAudio(_ recording: URL) async -> Bool {
    (try? BlockReader(recording: recording, blockLength: Block.sampleRate)) != nil
  }

  // MARK: - The queue

  /// The turns of the Entries that are waiting.
  private var turns: [Int] { records.compactMap(\.details.turn) }

  /// The waiting Entry whose turn comes first.
  private var next: Record? {
    records.filter { $0.details.state == .waiting }
      .min { ($0.details.turn ?? 0) < ($1.details.turn ?? 0) }
  }

  /// See to it that the queue is being worked through, if anything is in it.
  private func workThroughQueue() {
    guard worker == nil, next != nil else { return }
    worker = Task { await transcribeWaiting() }
  }

  /// Transcribe the waiting Entries one at a time until none is left.
  private func transcribeWaiting() async {
    defer { worker = nil }
    guard let transcriber = try? await transcriber() else {
      // Nothing is going to happen that is worth staying awake for.
      for id in Array(members.keys) { leaveBackground(id, finished: false) }
      return
    }
    while next != nil {
      // The Action uses the same transcriber. Until it is done with it no
      // Entry has begun, and the person may yet change which goes first.
      await transcriber.waitUntilFree()
      if let next { await transcribe(next, with: transcriber) }
    }
  }

  /// Run the Transcription of one Entry, and record how it ended.
  private func transcribe(_ record: Record, with transcriber: Transcriber<R>) async {
    let id = record.id
    // If even this cannot be written, neither can the Transcript be, and a
    // crash would go unnoticed at the next launch.
    guard move(id, to: .transcribing) else {
      move(id, to: .failed)
      return
    }

    // Each update holds everything the ones before it did, so a screen that
    // falls behind the recognizer skips to the latest instead of queueing
    // them, and the recognizer never waits for the screen.
    let (updates, reports) = AsyncStream.makeStream(
      of: TranscriptionUpdate.self, bufferingPolicy: .bufferingNewest(1))
    let audio = folder.audio(of: id, details: record.details)
    let task = Task {
      defer { reports.finish() }
      return try await transcriber.transcribe(audio, following: { reports.yield($0) })
    }
    running = (id, task)
    for await latest in updates where running?.task == task {
      update(id) {
        $0.progress = latest.fraction
        $0.liveText = latest.text
      }
      members[id]?.report(latest.fraction)
    }
    let outcome = await task.result

    // Once cancelled, the Entry may already be waiting to be tried again, so
    // how this Transcription ended no longer says anything about it.
    guard running?.task == task else { return }
    running = nil
    do {
      try folder.write(outcome.get(), by: model, of: id)
      move(id, to: .finished)
      searchEntries()
    } catch is CancellationError {
      move(id, to: .cancelled)
    } catch {
      move(id, to: .failed)
    }
  }

  /// Cancel the Transcription that is running, leaving it to the caller to say
  /// what becomes of its Entry.
  private func stopRunning() {
    running?.task.cancel()
    running = nil
  }

  // MARK: - In the background

  /// Keep the app going in the background until the Entry `id` has been dealt
  /// with.
  private func continueInBackground(_ id: UUID) {
    guard let continued, members[id] == nil else { return }
    members[id] = continued.add { [weak self] _ in self?.interrupt(id) }
  }

  /// Give up the Entry `id` if it is being transcribed, now that the system no
  /// longer lets the app run in the background. One that is waiting has lost
  /// nothing, and has its turn when the app is next open.
  private func interrupt(_ id: UUID) {
    guard running?.id == id else { return }
    stopRunning()
    move(id, to: .interrupted)
  }

  /// Stop counting on the background for the Entry `id`.
  private func leaveBackground(_ id: UUID, finished: Bool) {
    members.removeValue(forKey: id)?.end(finished: finished)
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
    let isWritten = (try? folder.write(record.details, of: id)) != nil
    // Last, because the app may be suspended as soon as nothing is underway.
    if record.entry.isUnderway {
      continueInBackground(id)
    } else {
      leaveBackground(id, finished: state == .finished)
    }
    return isWritten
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
