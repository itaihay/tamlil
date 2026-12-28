#if os(iOS)
import Foundation
internal import SherpaOnnxC
import TamlilCore

/// Tell voices apart with a segmentation model and an embedding model that sherpa-onnx runs.
///
/// The models are loaded when they are first needed, and stay in memory until `release()`.
public actor SherpaSpeakers: SpeakerEngine {
  /// Why a Stretch could not be searched, where the person is told no more than that.
  public enum EngineError: Error, Equatable {
    /// A model is absent from the directory.
    case missingFile(String)
    /// Every file is present, but the engine refused them.
    case rejected
    /// The engine gave nothing back.
    case noResult
  }

  public static let segmentationFile = "speaker-segmentation.int8.onnx"
  public static let embeddingFile = "speaker-embedding.onnx"

  /// How far apart two spans of speech are, by the angle between their embeddings, before
  /// they count as two voices. Lower finds more Speakers. It is what #43 compared the models
  /// with, and is provisional until #44 has tried it on real meetings.
  private static let threshold: Float = 0.7

  /// How many threads each model runs on. #49 measures on the phone what is best.
  private static let threadCount: Int32 = 2

  /// The most speech that the embedding of a voice is made from, in samples. A minute tells a
  /// voice well, and the memory it takes grows with it.
  private static let embeddedLength = 60 * Block.sampleRate

  /// The least speech without anybody else in it that an embedding is made from, in samples, if
  /// the voice talks for longer. Half a second of the scripted conversation was too far from the
  /// rest of the same voice to know it by (0.43), and a whole one was close enough (0.26).
  private static let shortestAlone = Block.sampleRate

  /// How the work divides up, as measured on the scripted conversation: looking for where there
  /// is speech, of which the engine says nothing until it is done, and then hearing the voices in
  /// it. The rest is an embedding for each voice.
  private static let shareOfSearching = 0.2
  private static let shareOfHearing = 0.7

  public nonisolated let models: SpeakerModels

  private let directory: URL
  private var loaded: LoadedSpeakerModels?

  /// Work with the files in `directory`, which `models` identifies. Nothing is read yet.
  public init(directory: URL, models: SpeakerModels) {
    self.directory = directory
    self.models = models
  }

  public func release() { loaded = nil }

  public func voices(
    in stretch: [Float], reporting report: @escaping @Sendable (Double) -> Void
  ) throws -> StretchVoices {
    let engine = try load()
    try Task.checkCancellation()
    // The engine numbers its voices as it groups them, and may leave a number out.
    var voices: [Int32: Int] = [:]
    let turns = try engine.turns(in: stretch) { heard in
      report(Self.shareOfSearching + Self.shareOfHearing * heard)
    }
    .map { turn in
      let voice = voices[turn.speaker, default: voices.count]
      voices[turn.speaker] = voice
      return SpeakerTurn(start: Double(turn.start), end: Double(turn.end), voice: voice)
    }

    var embeddings: [[Float]] = []
    for voice in 0..<voices.count {
      try Task.checkCancellation()
      let speech = Self.speech(of: voice, in: stretch, turns: turns)
      embeddings.append(try engine.embedding(of: speech))
      let left = 1 - Self.shareOfSearching - Self.shareOfHearing
      report(1 - left * Double(voices.count - embeddings.count) / Double(voices.count))
    }
    return StretchVoices(turns: turns, embeddings: embeddings)
  }

  /// Return the models that are in memory, or load them.
  private func load() throws -> LoadedSpeakerModels {
    if let loaded { return loaded }
    let files = [Self.segmentationFile, Self.embeddingFile].map(directory.appendingPathComponent)
    for file in files where !FileManager.default.fileExists(atPath: file.path) {
      throw EngineError.missingFile(file.lastPathComponent)
    }
    let models = try LoadedSpeakerModels(
      segmentation: files[0], embedding: files[1], threshold: Self.threshold,
      threadCount: Self.threadCount)
    loaded = models
    return models
  }

  /// Return the samples in which `voice` talks and nobody else does, or if there are hardly any
  /// all in which it talks, up to `embeddedLength`.
  private static func speech(
    of voice: Int, in stretch: [Float], turns: [SpeakerTurn]
  ) -> [Float] {
    /// Return the place of a time in the Stretch, which the engine may overshoot a little.
    func sample(at time: TimeInterval) -> Int {
      min(max(Int((time * Double(Block.sampleRate)).rounded()), 0), stretch.count)
    }

    let own = turns.filter { $0.voice == voice }
    let others = turns.filter { $0.voice != voice }
    var alone: [Float] = []
    for turn in own where alone.count < embeddedLength {
      var start = sample(at: turn.start)
      let end = sample(at: turn.end)
      // They are in the order they start, so what is before each has nobody else in it.
      for other in others where other.start < turn.end && other.end > turn.start {
        let next = min(sample(at: other.start), end)
        if next > start { alone += stretch[start..<next] }
        start = max(start, sample(at: other.end))
      }
      if end > start { alone += stretch[start..<end] }
    }
    if alone.count < shortestAlone {
      alone = []
      for turn in own {
        let (start, end) = (sample(at: turn.start), sample(at: turn.end))
        if end > start { alone += stretch[start..<end] }
      }
    }
    return Array(alone.prefix(embeddedLength))
  }
}

/// Own the engine's two handles, which Swift does not manage. Only the actor above uses them,
/// one call at a time.
private final class LoadedSpeakerModels {
  private let detector: OpaquePointer
  private let extractor: OpaquePointer

  /// Load both models. Two voices are as far apart as `threshold` says.
  init(segmentation: URL, embedding: URL, threshold: Float, threadCount: Int32) throws {
    // The configuration borrows its strings, so they are kept alive as C strings until both
    // handles have been created.
    let segmentationPath = strdup(segmentation.path)
    let embeddingPath = strdup(embedding.path)
    let provider = strdup("cpu")
    defer {
      free(segmentationPath)
      free(embeddingPath)
      free(provider)
    }

    var config = SherpaOnnxOfflineSpeakerDiarizationConfig()
    config.segmentation.pyannote.model = UnsafePointer(segmentationPath)
    config.segmentation.num_threads = threadCount
    config.segmentation.provider = UnsafePointer(provider)
    config.embedding.model = UnsafePointer(embeddingPath)
    config.embedding.num_threads = threadCount
    config.embedding.provider = UnsafePointer(provider)
    // Not known, so the threshold decides how many voices there are.
    config.clustering.num_clusters = -1
    config.clustering.threshold = threshold
    // Speech shorter than the first is left out, and a pause shorter than the second does not
    // end a turn. Both are in seconds, and the engine's own defaults.
    config.min_duration_on = 0.3
    config.min_duration_off = 0.5

    guard let detector = SherpaOnnxCreateOfflineSpeakerDiarization(&config) else {
      throw SherpaSpeakers.EngineError.rejected
    }
    guard let extractor = SherpaOnnxCreateSpeakerEmbeddingExtractor(&config.embedding) else {
      SherpaOnnxDestroyOfflineSpeakerDiarization(detector)
      throw SherpaSpeakers.EngineError.rejected
    }
    self.detector = detector
    self.extractor = extractor
  }

  deinit {
    SherpaOnnxDestroyOfflineSpeakerDiarization(detector)
    SherpaOnnxDestroySpeakerEmbeddingExtractor(extractor)
  }

  /// What the engine calls back with how far it is, which has to reach it as a pointer.
  private final class Report {
    let report: (Double) -> Void

    init(_ report: @escaping (Double) -> Void) { self.report = report }
  }

  /// Return who talks when in `samples`, in the order they start.
  ///
  /// `report` is given the share of the speech that was heard, from 0 to 1. It is silent while
  /// the engine first looks for where there is speech, which it does in one go.
  func turns(
    in samples: [Float], reporting report: @escaping (Double) -> Void
  ) throws -> [SherpaOnnxOfflineSpeakerDiarizationSegment] {
    let report = Report(report)
    let result = withExtendedLifetime(report) {
      SherpaOnnxOfflineSpeakerDiarizationProcessWithCallback(
        detector, samples, Int32(samples.count),
        { done, total, report in
          if let report, total > 0 {
            Unmanaged<Report>.fromOpaque(report).takeUnretainedValue()
              .report(Double(done) / Double(total))
          }
          // The engine ignores it.
          return 0
        }, Unmanaged.passUnretained(report).toOpaque())
    }
    guard let result else { throw SherpaSpeakers.EngineError.noResult }
    defer { SherpaOnnxOfflineSpeakerDiarizationDestroyResult(result) }
    // There is no array at all when nobody was heard.
    guard let turns = SherpaOnnxOfflineSpeakerDiarizationResultSortByStartTime(result) else {
      return []
    }
    defer { SherpaOnnxOfflineSpeakerDiarizationDestroySegment(turns) }
    let count = SherpaOnnxOfflineSpeakerDiarizationResultGetNumSegments(result)
    return Array(UnsafeBufferPointer(start: turns, count: Int(count)))
  }

  /// Return what the voice in `samples` sounds like, as a vector of length 1, or of zeros if they
  /// are too few to tell.
  func embedding(of samples: [Float]) throws -> [Float] {
    guard let stream = SherpaOnnxSpeakerEmbeddingExtractorCreateStream(extractor) else {
      throw SherpaSpeakers.EngineError.noResult
    }
    defer { SherpaOnnxDestroyOnlineStream(stream) }
    SherpaOnnxOnlineStreamAcceptWaveform(
      stream, Int32(Block.sampleRate), samples, Int32(samples.count))
    SherpaOnnxOnlineStreamInputFinished(stream)
    let count = Int(SherpaOnnxSpeakerEmbeddingExtractorDim(extractor))
    let nothing = [Float](repeating: 0, count: count)
    guard SherpaOnnxSpeakerEmbeddingExtractorIsReady(extractor, stream) == 1 else {
      return nothing
    }
    guard let vector = SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(extractor, stream)
    else { throw SherpaSpeakers.EngineError.noResult }
    defer { SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(vector) }
    let values = Array(UnsafeBufferPointer(start: vector, count: count))
    let length = values.reduce(0) { $0 + $1 * $1 }.squareRoot()
    // Of less than about a tenth of a second the model makes values that are no numbers.
    return length > 0 && length.isFinite ? values.map { $0 / length } : nothing
  }
}
#endif
