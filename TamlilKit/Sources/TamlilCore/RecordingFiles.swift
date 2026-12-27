import Foundation

/// What is written to disk about one Recording beside its audio, whoever keeps it.
protocol RecordingDetails: Codable, Sendable {
  /// The latest format, which is the one that is written.
  static var currentFormat: Int { get }

  /// The format it was read in.
  var formatVersion: Int { get set }

  var name: String { get }
  var dateAdded: Date { get }

  /// The SHA-256 of the audio in hexadecimal.
  var audioDigest: String { get }

  /// The name of the audio file within the folder of the Recording.
  var audioFile: String { get }

  var state: Entry.State { get set }

  /// The place in the queue of one that is waiting: the lowest goes first.
  var turn: Int? { get set }

  var options: TranscriptionOptions { get set }

  /// What `Transcript.openingLine` says, or `nil` if that is not known or there is no
  /// Transcript.
  var openingLine: String? { get set }

  var length: TimeInterval? { get }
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

/// Hold what is written to disk of the Summary of a Recording.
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

/// Read and write the files of Recordings that Tamlil keeps, each in a folder of plain files
/// as ADR 0004 describes.
///
/// It knows nothing of the queue: what the state of a Recording should be is for the
/// `RecordingStore` to decide, and only recorded here.
struct RecordingFiles<Details: RecordingDetails>: Sendable {
  /// A file was written by a later version of Tamlil than this one.
  private struct UnknownFormat: Error {}

  /// Where every complete Recording has a folder, named by its id.
  private let complete: URL

  /// Where the folder of a Recording is put together before it is moved into place, and
  /// taken apart once it is deleted. It lies beside `complete` so that neither move
  /// crosses to another volume.
  private let incoming: URL

  /// Keep the files of each in a folder inside `name`, a directory in `directory`.
  init(in name: String, of directory: URL) {
    complete = directory.appending(path: name, directoryHint: .isDirectory)
    incoming = directory.appending(path: "Incoming", directoryHint: .isDirectory)
  }

  /// Delete what was left behind by an addition or a deletion that was cut
  /// short.
  func removeLeftovers() {
    try? FileManager.default.removeItem(at: incoming)
  }

  /// Read the details of every Recording, in no particular order.
  ///
  /// A folder that cannot be understood is passed over and left as it is, so
  /// that one that is damaged, or from a later version, does not take the
  /// rest with it.
  func readAll() -> [(id: UUID, details: Details)] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: complete.path)) ?? []
    return names.compactMap { name in
      guard let id = UUID(uuidString: name),
        let data = try? Data(contentsOf: detailsFile(of: id)),
        let details = try? JSONDecoder().decode(Details.self, from: data),
        details.formatVersion <= Details.currentFormat
      else { return nil }
      return (id, details)
    }
  }

  /// Replace the details of the Recording `id`, in the current format even if they
  /// were read from an older one.
  func write(_ details: Details, of id: UUID) throws {
    var details = details
    details.formatVersion = Details.currentFormat
    try JSONEncoder().encode(details).write(to: detailsFile(of: id), options: .atomic)
  }

  /// Copy `recording` into a new folder `id` with these `details` and, if there
  /// is one already, the `transcript` that `model` made of it and its `summary`.
  ///
  /// The folder appears complete or, when this throws, not at all. Being
  /// asynchronous and bound to no actor, the copying keeps off the main one.
  func add(
    _ recording: URL, as id: UUID, details: Details, transcript: Transcript?,
    by model: ModelID, summary: Summary?
  ) async throws {
    let files = FileManager.default
    let staging = incoming.appending(path: id.uuidString, directoryHint: .isDirectory)
    defer { try? files.removeItem(at: staging) }

    try files.createDirectory(at: staging, withIntermediateDirectories: true)
    try files.copyItem(at: recording, to: staging.appending(path: details.audioFile))
    try JSONEncoder().encode(details).write(to: staging.appending(path: Self.detailsName))
    if let transcript { try write(transcript, by: model, in: staging) }
    if let summary { try write(summary, in: staging) }
    try files.createDirectory(at: complete, withIntermediateDirectories: true)
    try files.moveItem(at: staging, to: folder(of: id))
  }

  /// Delete the Recording `id`, with its audio, its Transcripts and its Summary.
  ///
  /// It leaves its place in one move or, when this throws, not at all, so
  /// that no part of it is ever found without the rest. What cannot be deleted
  /// after that is left for `removeLeftovers()`.
  func remove(_ id: UUID) throws {
    let files = FileManager.default
    let removed = incoming.appending(path: id.uuidString, directoryHint: .isDirectory)
    try files.createDirectory(at: incoming, withIntermediateDirectories: true)
    try files.moveItem(at: folder(of: id), to: removed)
    try? files.removeItem(at: removed)
  }

  /// Return where the audio of the Recording `id` is.
  func audio(of id: UUID, details: Details) -> URL {
    folder(of: id).appending(path: details.audioFile)
  }

  /// Save the Transcript that `model` made of the Recording `id`, in place of any
  /// that the same model made before.
  func write(_ transcript: Transcript, by model: ModelID, of id: UUID) throws {
    try write(transcript, by: model, in: folder(of: id))
  }

  /// Save a Transcript in the folder of a Recording, wherever that is so far.
  private func write(_ transcript: Transcript, by model: ModelID, in folder: URL) throws {
    let saved = SavedTranscript(
      formatVersion: SavedTranscript.currentFormat, model: model,
      segments: transcript.segments.map(SavedTranscript.SavedSegment.init))
    let file = transcriptFile(by: model, in: folder)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(saved).write(to: file, options: .atomic)
  }

  /// Read the Transcript that `model` made of the Recording `id`, or else one that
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

  /// Save the Summary of the Recording `id`, in place of any it had.
  func write(_ summary: Summary, of id: UUID) throws {
    try write(summary, in: folder(of: id))
  }

  /// Save a Summary in the folder of a Recording, wherever that is so far.
  private func write(_ summary: Summary, in folder: URL) throws {
    try JSONEncoder().encode(SavedSummary(summary))
      .write(to: folder.appending(path: Self.summaryName), options: .atomic)
  }

  /// Read the Summary of the Recording `id`, or return `nil` when there is none that can be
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

  /// Return the SHA-256 of `file` in hexadecimal. Like the copying, this keeps off the
  /// main actor.
  func digest(of file: URL) async throws -> String { try sha256(of: file) }

  private static func readTranscript(from file: URL) throws -> Transcript {
    let saved = try JSONDecoder().decode(SavedTranscript.self, from: Data(contentsOf: file))
    guard saved.formatVersion <= SavedTranscript.currentFormat else { throw UnknownFormat() }
    return Transcript(segments: saved.segments.map(\.segment))
  }

  private static var detailsName: String { "details.json" }
  private static var summaryName: String { "Summary.json" }

  private func folder(of id: UUID) -> URL {
    complete.appending(path: id.uuidString, directoryHint: .isDirectory)
  }

  private func detailsFile(of id: UUID) -> URL {
    folder(of: id).appending(path: Self.detailsName)
  }

  private func summaryFile(of id: UUID) -> URL {
    folder(of: id).appending(path: Self.summaryName)
  }

  /// Name the file after the model, which is what keeps a Recording from ever
  /// holding two Transcripts by the same one.
  private func transcriptFile(by model: ModelID, in folder: URL) -> URL {
    let name = [model.repository, model.commit, model.variant].joined(separator: "@")
      .replacingOccurrences(of: "/", with: "--")
    return folder.appending(path: "Transcripts", directoryHint: .isDirectory)
      .appending(path: "\(name).json")
  }
}
