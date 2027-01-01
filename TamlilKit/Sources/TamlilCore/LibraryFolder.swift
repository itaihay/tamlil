import Foundation

/// Hold what is written to disk about one Entry, beside its audio.
///
/// Later versions of Tamlil read what this one writes, so a change to these
/// fields has to raise `currentFormat` and keep the older ones readable.
struct EntryDetails: RecordingDetails {
  /// 2 added `includesTimestamps`, 3 `folder`, 4 `tags`, 5 `length` and
  /// `openingLine`, 6 `detectsSpeakers`, `includesSpeakers` and `speakers`, and 7 the state
  /// `notStarted`.
  static let currentFormat = 7

  var formatVersion = currentFormat
  var name: String
  let dateAdded: Date

  /// The SHA-256 of the audio in hexadecimal, by which a file added twice is
  /// recognized.
  let audioDigest: String

  /// The name of the audio file within the Entry's folder.
  let audioFile: String

  var state: Entry.State

  /// The place in the Line of an Entry that is waiting: the lowest goes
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

  var shownModel: ModelID?

  /// Whether Speakers are detected after its text, or `nil` in an Entry from before they could be.
  var detectsSpeakers: Bool?

  /// Whether the Transcript is shown with its Speakers, or `nil` in an Entry from before it
  /// had any.
  var includesSpeakers: Bool?

  var speakers: SpeakerState?

  /// How many Speakers there are to be at most, or `nil` for Automatic.
  ///
  /// It did not raise the format: an earlier version of Tamlil can do without it, and detects as
  /// many as it finds.
  var speakerLimit: Int?

  /// The options in the form the rest of the app knows them.
  var options: TranscriptionOptions {
    get {
      TranscriptionOptions(
        includesTimestamps: includesTimestamps ?? true, detectsSpeakers: detectsSpeakers ?? false,
        includesSpeakers: includesSpeakers ?? true, speakerLimit: speakerLimit)
    }
    set {
      includesTimestamps = newValue.includesTimestamps
      detectsSpeakers = newValue.detectsSpeakers
      includesSpeakers = newValue.includesSpeakers
      speakerLimit = newValue.effectiveSpeakerLimit
    }
  }
}

/// Hold what is written to disk of the Folders, all in one file.
private struct SavedFolders: Codable {
  static let currentFormat = 1

  let formatVersion: Int
  let folders: [FolderTree.Node]
}

/// Hold what is written to disk of the Tags, all in one file.
private struct SavedTags: Codable {
  /// 2 added the `spellings` of a Tag.
  static let currentFormat = 2

  let formatVersion: Int
  let tags: [TagList.Item]
}

/// Say where the Library's files are, laid out as ADR 0004, ADR 0006 and ADR 0009 describe,
/// and read and write the lists of its Folders and its Tags.
///
/// Its name means the directory they are in, not one of the person's Folders.
struct LibraryFolder: Sendable {
  /// A file was written by a later version of Tamlil than this one.
  private struct UnknownFormat: Error {}

  /// The Folders in a file contradict each other.
  private struct ImpossibleFolders: Error {}

  /// The files of every Entry.
  let entries: RecordingFiles<EntryDetails>

  /// The list of Folders, which is missing until the first is made.
  private let foldersFile: URL

  /// The list of Tags, which is missing until the first is made, and in a Library from before
  /// there was one.
  private let tagsFile: URL

  init(directory: URL) {
    entries = RecordingFiles(in: "Entries", of: directory)
    foldersFile = directory.appending(path: "Folders.json")
    tagsFile = directory.appending(path: "Tags.json")
  }

  /// Read the Folders, of which there are none before the first is made.
  ///
  /// - Throws: When there is a list of them that cannot be understood.
  func readFolders() throws -> FolderTree {
    guard let data = try contents(of: foldersFile) else { return FolderTree() }
    let saved = try JSONDecoder().decode(SavedFolders.self, from: data)
    guard saved.formatVersion <= SavedFolders.currentFormat else { throw UnknownFormat() }
    guard let folders = FolderTree(nodes: saved.folders) else { throw ImpossibleFolders() }
    return folders
  }

  /// Replace the list of Folders.
  func write(_ folders: FolderTree) throws {
    try write(
      SavedFolders(formatVersion: SavedFolders.currentFormat, folders: folders.nodes),
      to: foldersFile)
  }

  /// Read the Tags, or return an empty list if there is none on disk.
  ///
  /// - Throws: When there is one that cannot be understood.
  func readTags() throws -> TagList {
    guard let data = try contents(of: tagsFile) else { return TagList() }
    let saved = try JSONDecoder().decode(SavedTags.self, from: data)
    guard saved.formatVersion <= SavedTags.currentFormat else { throw UnknownFormat() }
    return TagList(items: saved.tags)
  }

  /// Replace the list of Tags.
  func write(_ tags: TagList) throws {
    try write(SavedTags(formatVersion: SavedTags.currentFormat, tags: tags.items), to: tagsFile)
  }

  /// Return what is in `file`, or `nil` if there is no such file.
  private func contents(of file: URL) throws -> Data? {
    do {
      return try Data(contentsOf: file)
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    }
  }

  private func write(_ saved: some Encodable, to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(saved).write(to: file, options: .atomic)
  }
}
