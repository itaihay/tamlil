import CryptoKit
import Foundation

/// Hold what is written to disk about one Entry, beside its audio.
///
/// Later versions of Tamlil read what this one writes, so a change to these
/// fields has to raise `currentFormat` and keep the older ones readable.
struct EntryDetails: Codable, Sendable {
  /// 2 added `includesTimestamps`, 3 `folder`, 4 `tags`, and 5 `length`
  /// and `openingLine`.
  static let currentFormat = 5

  fileprivate(set) var formatVersion = currentFormat
  var name: String
  let dateAdded: Date

  /// The SHA-256 of the audio in hexadecimal, by which a file added twice is
  /// recognized.
  let audioDigest: String

  /// The name of the audio file within the Entry's folder.
  let audioFile: String

  var state: Entry.State

  /// The place in the queue of an Entry that is waiting: the lowest goes
  /// first. Turns are compared with each other and mean nothing else.
  var turn: Int?

  /// Whether the Transcript is shown with timestamps, or `nil` in an Entry
  /// from before that could be chosen, when it always was.
  var includesTimestamps: Bool?

  /// The Folder it is in, or `nil` on the main page, where every Entry from
  /// before there were Folders is. One that does not exist means the main page
  /// too, and is kept in case the list of Folders can be read again.
  var folder: UUID?

  /// Its Tags in order, or `nil` in an Entry from before there were any.
  var tags: [Tag]?

  /// How long the Recording is in seconds, or `nil` if that is not known.
  var length: TimeInterval?

  /// What `Transcript.openingLine` says, which is empty when there was no speech, or
  /// `nil` if that is not known or there is no Transcript.
  var openingLine: String?

  /// The options in the form the rest of the app knows them.
  var options: TranscriptionOptions {
    TranscriptionOptions(includesTimestamps: includesTimestamps ?? true)
  }
}

/// Hold what is written to disk of one Transcript.
private struct SavedTranscript: Codable {
  /// 2 added `words`.
  static let currentFormat = 2

  /// One Segment, under names that do not change with the type in memory.
  struct SavedSegment: Codable {
    let start: TimeInterval
    let end: TimeInterval
    let text: String

    /// Its words, or `nil` when their times are not known, as in a Transcript
    /// from before they were kept.
    let words: [SavedWord]?

    init(_ segment: Segment) {
      start = segment.start
      end = segment.end
      text = segment.text
      words = segment.words?.map { SavedWord(start: $0.start, text: $0.text) }
    }

    /// The Segment in the form the rest of the app knows it.
    var segment: Segment {
      Segment(
        start: start, end: end, text: text,
        words: words?.map { Word(start: $0.start, text: $0.text) })
    }
  }

  /// One word of a Segment, with the space before it.
  struct SavedWord: Codable {
    let start: TimeInterval
    let text: String
  }

  let formatVersion: Int
  let model: ModelID
  let segments: [SavedSegment]
}

/// Hold what is written to disk of the Summary of an Entry.
private struct SavedSummary: Codable {
  static let currentFormat = 1

  let formatVersion: Int
  let text: String
  let model: ModelID
  let template: String
  let description: String?
  let dateMade: Date

  init(_ summary: Summary) {
    formatVersion = Self.currentFormat
    text = summary.text
    model = summary.model
    template = summary.template
    description = summary.description
    dateMade = summary.dateMade
  }

  /// The Summary in the form the rest of the app knows it.
  var summary: Summary {
    Summary(
      text: text, model: model, template: template, description: description, dateMade: dateMade)
  }
}

/// Hold what is written to disk of the Folders, all in one file.
private struct SavedFolders: Codable {
  static let currentFormat = 1

  let formatVersion: Int
  let folders: [FolderTree.Node]
}

/// Read and write the Library's files, laid out as ADR 0004 and ADR 0006
/// describe.
///
/// Its name means the directory they are in, not one of the person's Folders.
///
/// It knows nothing of the queue: what an Entry's state should be is for the
/// `Library` to decide, and only recorded here.
struct LibraryFolder: Sendable {
  /// A file was written by a later version of Tamlil than this one.
  private struct UnknownFormat: Error {}

  /// The Folders in a file contradict each other.
  private struct ImpossibleFolders: Error {}

  /// Where every complete Entry has a folder, named by its id.
  private let entries: URL

  /// Where an Entry is put together before it is moved into place, and taken
  /// apart once it is deleted. It lies beside `entries` so that neither move
  /// crosses to another volume.
  private let incoming: URL

  /// The list of Folders, which is missing until the first is made.
  private let foldersFile: URL

  init(directory: URL) {
    entries = directory.appending(path: "Entries", directoryHint: .isDirectory)
    incoming = directory.appending(path: "Incoming", directoryHint: .isDirectory)
    foldersFile = directory.appending(path: "Folders.json")
  }

  /// Delete what was left behind by an addition or a deletion that was cut
  /// short.
  func removeLeftovers() {
    try? FileManager.default.removeItem(at: incoming)
  }

  /// Read the details of every Entry, in no particular order.
  ///
  /// A folder that cannot be understood is passed over and left as it is, so
  /// that one damaged Entry, or one from a later version, does not take the
  /// rest of the Library with it.
  func readAll() -> [(id: UUID, details: EntryDetails)] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: entries.path)) ?? []
    return names.compactMap { name in
      guard let id = UUID(uuidString: name),
        let data = try? Data(contentsOf: detailsFile(of: id)),
        let details = try? JSONDecoder().decode(EntryDetails.self, from: data),
        details.formatVersion <= EntryDetails.currentFormat
      else { return nil }
      return (id, details)
    }
  }

  /// Replace the details of the Entry `id`, in the current format even if they
  /// were read from an older one.
  func write(_ details: EntryDetails, of id: UUID) throws {
    var details = details
    details.formatVersion = EntryDetails.currentFormat
    try JSONEncoder().encode(details).write(to: detailsFile(of: id), options: .atomic)
  }

  /// Read the Folders, of which there are none before the first is made.
  ///
  /// - Throws: When there is a list of them that cannot be understood.
  func readFolders() throws -> FolderTree {
    let data: Data
    do {
      data = try Data(contentsOf: foldersFile)
    } catch CocoaError.fileReadNoSuchFile {
      return FolderTree()
    }
    let saved = try JSONDecoder().decode(SavedFolders.self, from: data)
    guard saved.formatVersion <= SavedFolders.currentFormat else { throw UnknownFormat() }
    guard let folders = FolderTree(nodes: saved.folders) else { throw ImpossibleFolders() }
    return folders
  }

  /// Replace the list of Folders.
  func write(_ folders: FolderTree) throws {
    let saved = SavedFolders(formatVersion: SavedFolders.currentFormat, folders: folders.nodes)
    try FileManager.default.createDirectory(
      at: foldersFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(saved).write(to: foldersFile, options: .atomic)
  }

  /// Copy `recording` into a new Entry `id` with these `details` and, if there
  /// is one already, the `transcript` that `model` made of it.
  ///
  /// The Entry appears complete or, when this throws, not at all. Being
  /// asynchronous and bound to no actor, the copying keeps off the main one.
  func add(
    _ recording: URL, as id: UUID, details: EntryDetails, transcript: Transcript?,
    by model: ModelID
  ) async throws {
    let files = FileManager.default
    let staging = incoming.appending(path: id.uuidString, directoryHint: .isDirectory)
    defer { try? files.removeItem(at: staging) }

    try files.createDirectory(at: staging, withIntermediateDirectories: true)
    try files.copyItem(at: recording, to: staging.appending(path: details.audioFile))
    try JSONEncoder().encode(details).write(to: staging.appending(path: Self.detailsName))
    if let transcript { try write(transcript, by: model, in: staging) }
    try files.createDirectory(at: entries, withIntermediateDirectories: true)
    try files.moveItem(at: staging, to: folder(of: id))
  }

  /// Delete the Entry `id`, with its audio, its Transcripts and its Summary.
  ///
  /// It leaves the Library in one move or, when this throws, not at all, so
  /// that no part of it is ever found without the rest. What cannot be deleted
  /// after that is left for `removeLeftovers()`.
  func remove(_ id: UUID) throws {
    let files = FileManager.default
    let removed = incoming.appending(path: id.uuidString, directoryHint: .isDirectory)
    try files.createDirectory(at: incoming, withIntermediateDirectories: true)
    try files.moveItem(at: folder(of: id), to: removed)
    try? files.removeItem(at: removed)
  }

  /// Return where the audio of the Entry `id` is.
  func audio(of id: UUID, details: EntryDetails) -> URL {
    folder(of: id).appending(path: details.audioFile)
  }

  /// Save the Transcript that `model` made of the Entry `id`, in place of any
  /// that the same model made before.
  func write(_ transcript: Transcript, by model: ModelID, of id: UUID) throws {
    try write(transcript, by: model, in: folder(of: id))
  }

  /// Save a Transcript in the folder of an Entry, wherever that is so far.
  private func write(_ transcript: Transcript, by model: ModelID, in folder: URL) throws {
    let saved = SavedTranscript(
      formatVersion: SavedTranscript.currentFormat, model: model,
      segments: transcript.segments.map(SavedTranscript.SavedSegment.init))
    let file = transcriptFile(by: model, in: folder)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(saved).write(to: file, options: .atomic)
  }

  /// Read the Transcript that `model` made of the Entry `id`, or else one that
  /// another model made, so that a Transcript stays readable once the app
  /// carries a newer model. Return `nil` when there is none that can be read.
  func transcript(of id: UUID, preferring model: ModelID) -> Transcript? {
    let preferred = transcriptFile(by: model, in: folder(of: id))
    let others =
      (try? FileManager.default.contentsOfDirectory(
        at: preferred.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
    let candidates = [preferred] + others.sorted { $0.path < $1.path }
    return candidates.lazy.compactMap { try? Self.readTranscript(from: $0) }.first
  }

  /// Return the opening line of the Transcript that `transcript(of:preferring:)` reads,
  /// or `nil` when there is none that can be read. This keeps off the main actor.
  func openingLine(of id: UUID, preferring model: ModelID) async -> String? {
    transcript(of: id, preferring: model)?.openingLine
  }

  /// Save the Summary of the Entry `id`, in place of any it had.
  func write(_ summary: Summary, of id: UUID) throws {
    try JSONEncoder().encode(SavedSummary(summary)).write(to: summaryFile(of: id), options: .atomic)
  }

  /// Read the Summary of the Entry `id`, or return `nil` when there is none that can be
  /// read.
  func summary(of id: UUID) -> Summary? {
    guard let data = try? Data(contentsOf: summaryFile(of: id)),
      let saved = try? JSONDecoder().decode(SavedSummary.self, from: data),
      saved.formatVersion <= SavedSummary.currentFormat
    else { return nil }
    return saved.summary
  }

  /// Return how long `recording` is in seconds, or `nil` if it opens but does not tell.
  /// This keeps off the main actor too.
  ///
  /// - Throws: When it cannot be opened the way a Transcription opens it.
  func length(of recording: URL) async throws -> TimeInterval? {
    try BlockReader(recording: recording, blockLength: Block.sampleRate).length
  }

  /// Return how large `file` is in bytes, or `nil` if that cannot be found out.
  func size(of file: URL) async -> Int? {
    try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize
  }

  /// Return the SHA-256 of `file` in hexadecimal, holding no more than a small
  /// part of it in memory. Like the copying, this keeps off the main actor.
  func digest(of file: URL) async throws -> String {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    var hash = SHA256()
    // Each part is released before the next is read, or a long Recording would
    // pile up in memory until the whole of it had been hashed.
    while try autoreleasepool(invoking: {
      guard let part = try handle.read(upToCount: 1 << 20), !part.isEmpty else { return false }
      hash.update(data: part)
      return true
    }) {}
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private static func readTranscript(from file: URL) throws -> Transcript {
    let saved = try JSONDecoder().decode(SavedTranscript.self, from: Data(contentsOf: file))
    guard saved.formatVersion <= SavedTranscript.currentFormat else { throw UnknownFormat() }
    return Transcript(segments: saved.segments.map(\.segment))
  }

  private static let detailsName = "details.json"

  private func folder(of id: UUID) -> URL {
    entries.appending(path: id.uuidString, directoryHint: .isDirectory)
  }

  private func detailsFile(of id: UUID) -> URL {
    folder(of: id).appending(path: Self.detailsName)
  }

  private func summaryFile(of id: UUID) -> URL {
    folder(of: id).appending(path: "Summary.json")
  }

  /// Name the file after the model, which is what keeps an Entry from ever
  /// holding two Transcripts by the same one.
  private func transcriptFile(by model: ModelID, in folder: URL) -> URL {
    let name = [model.repository, model.commit, model.variant].joined(separator: "@")
      .replacingOccurrences(of: "/", with: "--")
    return folder.appending(path: "Transcripts", directoryHint: .isDirectory)
      .appending(path: "\(name).json")
  }
}
