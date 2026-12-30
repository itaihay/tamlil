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

  /// The place in the Line of one that is waiting: the lowest goes first.
  var turn: Int? { get set }

  var options: TranscriptionOptions { get set }

  /// Where Speaker Detection stands, or `nil` if it has not begun, or was not asked for.
  var speakers: SpeakerState? { get set }

  /// What `Transcript.openingLine` says, or `nil` if that is not known or there is no
  /// Transcript.
  var openingLine: String? { get set }

  /// The model whose Transcript is shown, or `nil` in one from before there could be several.
  ///
  /// It did not raise the format: an earlier version of Tamlil can do without it, and shows
  /// the Transcript of its own model.
  var shownModel: ModelID? { get set }

  var length: TimeInterval? { get }

  /// Its Tags in order, or `nil` in one from before it could have any.
  var tags: [Tag]? { get set }
}

/// Hold what is written to disk of a Recording that was shared and is not listed yet, beside its
/// audio, for it not to be lost if the app is closed before it is.
struct ArrivalNote: Codable {
  /// 2 added `detectsSpeakers`, and 3 took both options out.
  static let currentFormat = 3

  var formatVersion = currentFormat
  let name: String

  /// The name of the audio file within the folder that is being put together.
  let audioFile: String

  let dateArrived: Date

  /// Its place among those that are arriving: the lowest came first. A clock may be set back.
  let order: Int

  /// Whether its Transcript is to have timestamps, in a note from when a Recording was shared with
  /// its options, or `nil` in any other.
  private(set) var includesTimestamps: Bool?

  /// Whether its Speakers are to be detected, or `nil` in a note from before that could be, or with
  /// no options.
  private(set) var detectsSpeakers: Bool?

  /// Whether a later launch has begun to take it in again. If it is still there after that, it
  /// may be what stopped the app.
  var wasTakenUpAgain = false

  /// The options it was shared with, which start it as soon as it is listed, or `nil` if the person
  /// is yet to choose them.
  var options: TranscriptionOptions? {
    includesTimestamps.map {
      TranscriptionOptions(includesTimestamps: $0, detectsSpeakers: detectsSpeakers ?? false)
    }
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

  /// How long the Transcription took in seconds. It did not raise the format, since nothing
  /// is lost without it.
  let timeTaken: TimeInterval?
}

/// Hold what `TranscriptVersion` needs of a saved Transcript.
private struct SavedVersion: Decodable {
  let formatVersion: Int
  let model: ModelID
  let timeTaken: TimeInterval?
}

/// Hold what is written to disk of one Labelling.
private struct SavedLabelling: Codable {
  /// 2 added `names`, 3 `merges`, and 4 what was heard in each Stretch and the number of Speakers.
  static let currentFormat = 4

  /// Say that one voice talks from `start` to `end`.
  struct SavedTurn: Codable {
    let start: TimeInterval
    let end: TimeInterval
    let voice: Int

    init(_ turn: SpeakerTurn) {
      start = turn.start
      end = turn.end
      voice = turn.voice
    }

    /// The turn in the form the rest of the app knows it.
    var turn: SpeakerTurn { SpeakerTurn(start: start, end: end, voice: voice) }
  }

  /// Say that several voices are one Speaker, and what each is called while they are.
  struct SavedMerge: Codable {
    let voices: [Int]
    let names: [Int: String]

    init(_ merge: Labelling.Merge) {
      voices = merge.voices
      names = merge.names
    }

    /// The Merge in the form the rest of the app knows it.
    var merge: Labelling.Merge { Labelling.Merge(voices: voices, names: names) }
  }

  /// Say what was heard in one Stretch.
  struct SavedStretch: Codable {
    /// With times from the start of the Recording, and voices by their place in `embeddings`.
    let turns: [SavedTurn]

    /// What each voice sounds like: the numbers one after another, each in the 4 bytes of a Float,
    /// the lowest first. As text they would take several times the room.
    let embeddings: [Data]

    init(_ heard: StretchVoices) {
      turns = heard.turns.map(SavedTurn.init)
      embeddings = heard.embeddings.map { embedding in
        Data(
          embedding.flatMap { value in
            withUnsafeBytes(of: value.bitPattern.littleEndian) { Array($0) }
          })
      }
    }

    /// The same in the form the rest of the app knows it.
    var heard: StretchVoices {
      StretchVoices(
        turns: turns.map(\.turn),
        embeddings: embeddings.map { data in
          let bytes = Array(data)
          return stride(from: 0, to: bytes.count - 3, by: 4).map { place in
            Float(
              bitPattern: bytes[place..<place + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) })
          }
        })
    }
  }

  /// Hold the Speakers of Automatic, while a number is chosen.
  struct SavedAutomatic: Codable {
    let turns: [SavedTurn]
    let names: [Int: String]
    let merges: [SavedMerge]
  }

  let formatVersion: Int

  /// The speech model of the Transcript it belongs to.
  let transcriptModel: ModelID

  let segmentationModel: ModelID
  let embeddingModel: ModelID
  let turns: [SavedTurn]

  /// What the person calls each voice that they gave a name, or `nil` in one from before that
  /// could be done.
  let names: [Int: String]?

  /// Which voices the person merged, or `nil` in one from before that could be done.
  let merges: [SavedMerge]?

  /// What was heard in each Stretch, or `nil` in one from before that was kept.
  let stretches: [SavedStretch]?

  /// How many Speakers the person says there are at most, or `nil` for Automatic.
  let speakerLimit: Int?

  /// What there is on Automatic, or `nil` while that is what is chosen.
  let automatic: SavedAutomatic?

  /// The voices that were given their name while a number was chosen, if any.
  let namedSince: [Int]?

  init(_ labelling: Labelling, ofTranscriptBy model: ModelID) {
    formatVersion = Self.currentFormat
    transcriptModel = model
    segmentationModel = labelling.models.segmentation
    embeddingModel = labelling.models.embedding
    turns = labelling.turns.map(SavedTurn.init)
    names = labelling.names
    merges = labelling.merges.map(SavedMerge.init)
    stretches = labelling.stretches?.map(SavedStretch.init)
    speakerLimit = labelling.speakerLimit
    automatic = labelling.automatic.map {
      SavedAutomatic(
        turns: $0.turns.map(SavedTurn.init), names: $0.names,
        merges: $0.merges.map(SavedMerge.init))
    }
    namedSince = labelling.namedSince.isEmpty ? nil : labelling.namedSince.sorted()
  }

  /// The Labelling in the form the rest of the app knows it.
  var labelling: Labelling {
    var labelling = Labelling(
      models: SpeakerModels(segmentation: segmentationModel, embedding: embeddingModel),
      turns: turns.map(\.turn), names: names ?? [:], merges: (merges ?? []).map(\.merge),
      stretches: stretches?.map(\.heard))
    labelling.speakerLimit = speakerLimit
    labelling.automatic = automatic.map {
      Labelling.AutomaticSpeakers(
        turns: $0.turns.map(\.turn), names: $0.names, merges: $0.merges.map(\.merge))
    }
    labelling.namedSince = Set(namedSince ?? [])
    return labelling
  }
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
/// It knows nothing of the Line: what the state of a Recording should be is for the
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

  /// Bring `recording` to where the folder `id` is put together, as the audio of that, by
  /// `moving` it or else by copying it, and return where it is now. `finish(_:with:)` does
  /// the rest. Nothing is left behind when this throws.
  func bringIn(_ recording: URL, as id: UUID, moving: Bool) throws -> URL {
    let files = FileManager.default
    let staging = staging(of: id)
    let audio = staging.appending(path: Self.audioName(for: recording))
    do {
      try files.createDirectory(at: staging, withIntermediateDirectories: true)
      if moving {
        try files.moveItem(at: recording, to: audio)
      } else {
        try files.copyItem(at: recording, to: audio)
      }
    } catch {
      removeIncoming(id)
      throw error
    }
    return audio
  }

  /// Keep the folder `id`, which has its audio but is still being put together, for the next
  /// launch to go on with if this one does not get to it.
  func write(_ note: ArrivalNote, of id: UUID) throws {
    try JSONEncoder().encode(note).write(to: noteFile(of: id), options: .atomic)
  }

  /// Read the notes of the Recordings that were still arriving when the app was closed, in the
  /// order they came. One that cannot be understood is passed over, as in `readAll()`.
  func readNotes() -> [(id: UUID, note: ArrivalNote)] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: incoming.path)) ?? []
    return names.compactMap { name -> (id: UUID, note: ArrivalNote)? in
      guard let id = UUID(uuidString: name),
        let data = try? Data(contentsOf: noteFile(of: id)),
        let note = try? JSONDecoder().decode(ArrivalNote.self, from: data),
        note.formatVersion <= ArrivalNote.currentFormat
      else { return nil }
      return (id, note)
    }
    .sorted { $0.note.order < $1.note.order }
  }

  /// Return where the audio is of the folder `id` that is being put together, as its `note`
  /// says.
  func incomingAudio(of id: UUID, note: ArrivalNote) -> URL {
    staging(of: id).appending(path: note.audioFile)
  }

  /// Give the folder `id`, which is being put together, its `details`, and move it into place.
  func finish(_ id: UUID, with details: Details) throws {
    let files = FileManager.default
    let staging = staging(of: id)
    // Replaced and not written over, since it may be linked to the file of another folder.
    try JSONEncoder().encode(details)
      .write(to: staging.appending(path: Self.detailsName), options: .atomic)
    try files.createDirectory(at: complete, withIntermediateDirectories: true)
    try files.moveItem(at: staging, to: folder(of: id))
  }

  /// Delete what there is of a folder `id` that is still being put together, if anything, and
  /// the note on it.
  func removeIncoming(_ id: UUID) {
    // First, or a folder that is half deleted could be gone on with.
    try? FileManager.default.removeItem(at: noteFile(of: id))
    try? FileManager.default.removeItem(at: staging(of: id))
  }

  /// Make a folder `id` with these `details` and all the files that the folder of the same id
  /// has in `others`, which has them too until it is removed. They take no space twice.
  ///
  /// The folder appears complete or, when this throws, not at all.
  func link<Other>(_ id: UUID, from others: RecordingFiles<Other>, details: Details) throws {
    defer { removeIncoming(id) }
    let files = FileManager.default
    try files.createDirectory(at: incoming, withIntermediateDirectories: true)
    try files.linkItem(at: others.folder(of: id), to: staging(of: id))
    try finish(id, with: details)
  }

  /// Name the audio file of a Recording that arrives as `file`. The extension is kept because
  /// it helps the system tell the format.
  static func audioName(for file: URL) -> String { "audio.\(file.pathExtension)" }

  /// Delete what was left behind by an addition or a deletion that was cut
  /// short. A folder with a note stays, since its audio may be the only copy there is.
  func removeLeftovers() {
    let files = FileManager.default
    for name in (try? files.contentsOfDirectory(atPath: incoming.path)) ?? [] {
      if let id = UUID(uuidString: (name as NSString).deletingPathExtension),
        files.fileExists(atPath: staging(of: id).path),
        files.fileExists(atPath: noteFile(of: id).path)
      {
        continue
      }
      try? files.removeItem(at: incoming.appending(path: name))
    }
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

  /// Copy `recording` into a new folder `id` with these `details`.
  ///
  /// The folder appears complete or, when this throws, not at all. Being
  /// asynchronous and bound to no actor, the copying keeps off the main one.
  func add(_ recording: URL, as id: UUID, details: Details) async throws {
    defer { removeIncoming(id) }
    _ = try bringIn(recording, as: id, moving: false)
    try finish(id, with: details)
  }

  /// Delete the Recording `id`, with its audio, its Transcripts, their Labellings and its Summary.
  ///
  /// It leaves its place in one move or, when this throws, not at all, so
  /// that no part of it is ever found without the rest. What cannot be deleted
  /// after that is left for `removeLeftovers()`.
  func remove(_ id: UUID) throws {
    let files = FileManager.default
    let removed = staging(of: id)
    try files.createDirectory(at: incoming, withIntermediateDirectories: true)
    try files.moveItem(at: folder(of: id), to: removed)
    try? files.removeItem(at: removed)
  }

  /// Make the folder `id` that of no Recording any more, while its audio stays where it is for
  /// someone who has yet to read it. `remove(_:)` deletes it afterwards.
  func disown(_ id: UUID) throws {
    try FileManager.default.removeItem(at: detailsFile(of: id))
  }

  /// Delete every folder that was disowned and is still there, because the app was closed
  /// before it was removed. A folder is never without details for any other reason.
  func removeDisowned() {
    let files = FileManager.default
    for name in (try? files.contentsOfDirectory(atPath: complete.path)) ?? [] {
      guard let id = UUID(uuidString: name), !files.fileExists(atPath: detailsFile(of: id).path)
      else { continue }
      try? remove(id)
    }
  }

  /// Return where the audio of the Recording `id` is.
  func audio(of id: UUID, details: Details) -> URL {
    folder(of: id).appending(path: details.audioFile)
  }

  /// Save the Transcript that `model` made of the Recording `id`, in place of any
  /// that the same model made before. It took `timeTaken` seconds, if that is known.
  func write(
    _ transcript: Transcript, by model: ModelID, in timeTaken: TimeInterval? = nil, of id: UUID
  ) throws {
    let saved = SavedTranscript(
      formatVersion: SavedTranscript.currentFormat, model: model,
      segments: transcript.segments.map(SavedTranscript.SavedSegment.init),
      timeTaken: timeTaken)
    let file = transcriptFile(by: model, in: folder(of: id))
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(saved).write(to: file, options: .atomic)
  }

  /// Read the Transcript that `model` made of the Recording `id`, or else one that
  /// another model made, so that a Transcript stays readable once the app
  /// carries a newer model. Return `nil` when there is none that can be read.
  func transcript(of id: UUID, preferring model: ModelID) -> Transcript? {
    savedTranscript(of: id, preferring: model)?.transcript
  }

  /// Read that Transcript, and say which model made it.
  func savedTranscript(
    of id: UUID, preferring model: ModelID
  ) -> (transcript: Transcript, model: ModelID)? {
    let preferred = transcriptFile(by: model, in: folder(of: id))
    let others =
      (try? FileManager.default.contentsOfDirectory(
        at: preferred.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
    let candidates = [preferred] + others.sorted { $0.path < $1.path }
    return candidates.lazy.compactMap { try? Self.readTranscript(from: $0) }.first
  }

  /// Return the Transcripts there are of the Recording `id`, in the same order every time.
  func versions(of id: UUID) -> [TranscriptVersion] {
    let files =
      (try? FileManager.default.contentsOfDirectory(
        at: transcripts(in: folder(of: id)), includingPropertiesForKeys: nil)) ?? []
    return files.sorted { $0.path < $1.path }.compactMap { file in
      guard let data = try? Data(contentsOf: file),
        let saved = try? JSONDecoder().decode(SavedVersion.self, from: data),
        saved.formatVersion <= SavedTranscript.currentFormat
      else { return nil }
      return TranscriptVersion(model: saved.model, timeTaken: saved.timeTaken)
    }
  }

  /// Save `labelling` as what its models heard in the Recording `id`, for the Transcript that
  /// `model` made of it, in place of any they heard before.
  func write(_ labelling: Labelling, ofTranscriptBy model: ModelID, of id: UUID) throws {
    let file = labellingFile(by: labelling.models, ofTranscriptBy: model, in: folder(of: id))
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(SavedLabelling(labelling, ofTranscriptBy: model))
      .write(to: file, options: .atomic)
  }

  /// Read the Labelling of the Transcript that `model` made of the Recording `id`, by the speaker
  /// `models` or else by others. Return `nil` when there is none that can be read.
  func labelling(
    of id: UUID, preferring models: SpeakerModels?, ofTranscriptBy model: ModelID
  ) -> Labelling? {
    let folder = folder(of: id)
    let preferred = models.map { labellingFile(by: $0, ofTranscriptBy: model, in: folder) }
    let others =
      FileManager.default.enumerator(
        at: labellings(ofTranscriptBy: model, in: folder), includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "json" } ?? []
    let candidates = [preferred].compactMap(\.self) + others.sorted { $0.path < $1.path }
    return candidates.lazy.compactMap { try? Self.readLabelling(from: $0) }.first
  }

  /// Read what exactly these speaker `models` heard for the Transcript that `model` made of the
  /// Recording `id`, or return `nil` when there is none that can be read.
  func labelling(by models: SpeakerModels, ofTranscriptBy model: ModelID, of id: UUID)
    -> Labelling?
  {
    try? Self.readLabelling(
      from: labellingFile(by: models, ofTranscriptBy: model, in: folder(of: id)))
  }

  /// Return the opening line of the Transcript that `transcript(of:preferring:)` reads,
  /// or `nil` when there is none that can be read. This keeps off the main actor.
  func openingLine(of id: UUID, preferring model: ModelID) async -> String? {
    transcript(of: id, preferring: model)?.openingLine
  }

  /// Save the Summary of the Recording `id`, in place of any it had.
  func write(_ summary: Summary, of id: UUID) throws {
    try JSONEncoder().encode(SavedSummary(summary)).write(to: summaryFile(of: id), options: .atomic)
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

  private static func readTranscript(
    from file: URL
  ) throws -> (transcript: Transcript, model: ModelID) {
    let saved = try JSONDecoder().decode(SavedTranscript.self, from: Data(contentsOf: file))
    guard saved.formatVersion <= SavedTranscript.currentFormat else { throw UnknownFormat() }
    return (Transcript(segments: saved.segments.map(\.segment)), saved.model)
  }

  private static func readLabelling(from file: URL) throws -> Labelling {
    let saved = try JSONDecoder().decode(SavedLabelling.self, from: Data(contentsOf: file))
    guard saved.formatVersion <= SavedLabelling.currentFormat else { throw UnknownFormat() }
    return saved.labelling
  }

  private static var detailsName: String { "details.json" }
  private static var summaryName: String { "Summary.json" }

  private func staging(of id: UUID) -> URL {
    incoming.appending(path: id.uuidString, directoryHint: .isDirectory)
  }

  /// It lies beside the folder and not in it, so that it does not move into place with that.
  private func noteFile(of id: UUID) -> URL {
    incoming.appending(path: "\(id.uuidString).json")
  }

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
    transcripts(in: folder).appending(path: "\(Self.fileName(for: model)).json")
  }

  /// Return the directory of what was heard in the Recording for the Transcript by `model`.
  private func labellings(ofTranscriptBy model: ModelID, in folder: URL) -> URL {
    folder.appending(path: "Labellings", directoryHint: .isDirectory)
      .appending(path: Self.fileName(for: model), directoryHint: .isDirectory)
  }

  /// Name the file after all three models, which is what keeps a Transcript from ever holding two
  /// Labellings by the same pair. Together they would be too long for one name.
  private func labellingFile(
    by models: SpeakerModels, ofTranscriptBy model: ModelID, in folder: URL
  ) -> URL {
    labellings(ofTranscriptBy: model, in: folder)
      .appending(path: Self.fileName(for: models.segmentation), directoryHint: .isDirectory)
      .appending(path: "\(Self.fileName(for: models.embedding)).json")
  }

  private static func fileName(for model: ModelID) -> String {
    [model.repository, model.commit, model.variant].joined(separator: "@")
      .replacingOccurrences(of: "/", with: "--")
  }

  private func transcripts(in folder: URL) -> URL {
    folder.appending(path: "Transcripts", directoryHint: .isDirectory)
  }
}
