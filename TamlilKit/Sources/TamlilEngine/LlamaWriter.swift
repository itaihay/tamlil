#if os(iOS)
import Foundation
internal import llama
import TamlilCore

/// Write Summaries with a Gemma 4 model that llama.cpp runs.
///
/// The model is loaded when it is first needed, and stays in memory until `release()`.
public actor LlamaWriter: SummaryWriter {
  /// Why the model could not be used.
  public enum EngineError: Error, Codable, Equatable {
    /// llama.cpp refused the file, or there was no memory for it.
    case notLoaded
    /// There was no memory for a text of the length that was asked for.
    case noContext
    /// llama.cpp gave up on a text, with this code.
    case notDecoded(Int32)
    /// The text has more tokens than can be read at once.
    case tooLong
  }

  /// Choose how a model is run.
  public struct Settings: Equatable, Sendable {
    /// How many tokens it reads and writes at once.
    public var context: Int

    /// How many of those are kept for writing.
    public var roomToWrite: Int

    /// Whether the file is used where it lies on disk instead of being copied into memory.
    public var mapsFile: Bool

    /// Run a model with these settings, by default those of `scripts/compare-summaries.py`.
    public init(context: Int = 8192, roomToWrite: Int = 2048, mapsFile: Bool = true) {
      self.context = context
      self.roomToWrite = roomToWrite
      self.mapsFile = mapsFile
    }
  }

  /// Count what a writer has done since it was made.
  public struct Tally: Codable, Equatable, Sendable {
    public var secondsLoading = 0.0
    public var secondsReading = 0.0
    public var secondsWriting = 0.0
    public var tokensRead = 0
    public var tokensWritten = 0

    /// How many texts it has written: the Summary, and the notes on each part.
    public var texts = 0

    /// How many of those it was still writing when it ran out of room.
    public var cutOff = 0

    /// What went wrong last, if anything did.
    public var problem: EngineError?

    /// Count from nothing.
    public init() {}
  }

  public nonisolated let model: ModelID
  public private(set) var tally = Tally()

  private let file: URL
  private let settings: Settings
  private var loaded: LoadedModel?

  /// Write with the model in `file`, which `model` identifies.
  public init(model: ModelID, file: URL, settings: Settings = Settings()) {
    self.model = model
    self.file = file
    self.settings = settings
  }

  /// Let go of the model and the memory it takes. It is loaded again when needed.
  public func release() { loaded = nil }

  public func canRead(_ request: SummaryRequest) throws -> Bool {
    let tokens = try load().tokens(of: Self.turn(asking: request.prompt))
    return tokens.count + settings.roomToWrite <= settings.context
  }

  public func write(
    _ request: SummaryRequest, following report: @escaping @Sendable (WriterUpdate) -> Void
  ) throws -> String {
    do {
      return try write(to: load(), Self.turn(asking: request.prompt), following: report)
    } catch let error as EngineError {
      tally.problem = error
      throw error
    }
  }

  /// Return `prompt` as Gemma 4 expects to be asked, for an answer without thinking first.
  ///
  /// It restates the template in the model's file, which only a Jinja engine can fill in.
  private static func turn(asking prompt: String) -> String {
    let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    return "<|turn>user\n\(prompt)<turn|>\n<|turn>model\n"
  }

  private func load() throws -> LoadedModel {
    if let loaded { return loaded }
    let start = ContinuousClock.now
    do {
      let model = try LoadedModel(file: file, settings: settings)
      tally.secondsLoading += start.secondsSince
      loaded = model
      return model
    } catch let error as EngineError {
      tally.problem = error
      throw error
    }
  }

  private func write(
    to model: LoadedModel, _ turn: String, following report: (WriterUpdate) -> Void
  ) throws -> String {
    let tokens = try model.tokens(of: turn)
    guard tokens.count + settings.roomToWrite <= settings.context else { throw EngineError.tooLong }
    model.startOver()
    tally.texts += 1

    var start = ContinuousClock.now
    var read = 0
    // A batch at a time, to tell how far it is and to stop soon after being cancelled.
    while read < tokens.count {
      try Task.checkCancellation()
      let batch = Array(tokens[read..<min(read + LoadedModel.batch, tokens.count)])
      try model.decode(batch)
      read += batch.count
      tally.tokensRead += batch.count
      report(WriterUpdate(fractionRead: Double(read) / Double(tokens.count)))
    }
    tally.secondsReading += start.secondsSince

    start = .now
    defer { tally.secondsWriting += start.secondsSince }
    // In bytes, because a token may end in the middle of a letter.
    var written: [UInt8] = []
    for _ in 0..<settings.roomToWrite {
      try Task.checkCancellation()
      guard let token = model.next() else { return Self.text(written) }
      written += model.bytes(of: token)
      tally.tokensWritten += 1
      report(WriterUpdate(fractionRead: 1, text: Self.text(written)))
      try model.decode([token])
    }
    tally.cutOff += 1
    return Self.text(written)
  }

  /// Return `bytes` as text, without the letter at its end that is only partly there.
  private static func text(_ bytes: [UInt8]) -> String {
    var text = String(decoding: bytes, as: UTF8.self)
    while text.last == "\u{FFFD}" { text.removeLast() }
    return text
  }
}

extension ContinuousClock.Instant {
  /// How many seconds have gone by since.
  fileprivate var secondsSince: Double { duration(to: .now) / .seconds(1) }
}

/// Hold a model in memory, with the room for one text.
private final class LoadedModel {
  /// The most tokens that are read in one go.
  static let batch = 512

  private let model: OpaquePointer
  private let context: OpaquePointer
  private let vocabulary: OpaquePointer
  private let sampler: UnsafeMutablePointer<llama_sampler>

  init(file: URL, settings: LlamaWriter.Settings) throws {
    llama_backend_init()
    var options = llama_model_default_params()
    options.load_mode = settings.mapsFile ? LLAMA_LOAD_MODE_MMAP : LLAMA_LOAD_MODE_NONE
    #if targetEnvironment(simulator)
      // The simulator's Metal lacks what llama.cpp needs.
      options.n_gpu_layers = 0
    #endif
    guard let model = llama_model_load_from_file(file.path, options) else {
      throw LlamaWriter.EngineError.notLoaded
    }

    var room = llama_context_default_params()
    room.n_ctx = UInt32(settings.context)
    room.n_batch = UInt32(Self.batch)
    room.n_ubatch = UInt32(Self.batch)
    room.n_seq_max = 1
    guard let context = llama_init_from_model(model, room) else {
      llama_model_free(model)
      throw LlamaWriter.EngineError.noContext
    }
    self.model = model
    self.context = context
    vocabulary = llama_model_get_vocab(model)

    // What llama-server did in the comparison: the model's own values and llama.cpp's
    // defaults, with the temperature and the seed that the script pins.
    sampler = llama_sampler_chain_init(llama_sampler_chain_default_params())
    llama_sampler_chain_add(sampler, llama_sampler_init_top_k(64))
    llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.95, 1))
    llama_sampler_chain_add(sampler, llama_sampler_init_min_p(0.05, 1))
    llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.3))
    llama_sampler_chain_add(sampler, llama_sampler_init_dist(1))
  }

  deinit {
    llama_sampler_free(sampler)
    llama_free(context)
    llama_model_free(model)
  }

  func tokens(of text: String) throws -> [llama_token] {
    let length = Int32(text.utf8.count)
    // Never more tokens than bytes, but for the one that marks the start.
    var tokens = [llama_token](repeating: 0, count: Int(length) + 8)
    let count = llama_tokenize(vocabulary, text, length, &tokens, Int32(tokens.count), true, true)
    guard count >= 0 else { throw LlamaWriter.EngineError.tooLong }
    return Array(tokens.prefix(Int(count)))
  }

  /// Forget the text before, and draw the same numbers again.
  func startOver() {
    llama_memory_clear(llama_get_memory(context), true)
    llama_sampler_reset(sampler)
  }

  func decode(_ tokens: [llama_token]) throws {
    var tokens = tokens
    let status = tokens.withUnsafeMutableBufferPointer {
      llama_decode(context, llama_batch_get_one($0.baseAddress, Int32($0.count)))
    }
    guard status == 0 else { throw LlamaWriter.EngineError.notDecoded(status) }
  }

  /// Choose what comes next, or return `nil` at the end.
  func next() -> llama_token? {
    let token = llama_sampler_sample(sampler, context, -1)
    return llama_vocab_is_eog(vocabulary, token) ? nil : token
  }

  func bytes(of token: llama_token) -> [UInt8] {
    var buffer = [CChar](repeating: 0, count: 256)
    let count = llama_token_to_piece(vocabulary, token, &buffer, Int32(buffer.count), 0, false)
    return buffer.prefix(max(0, Int(count))).map { UInt8(bitPattern: $0) }
  }
}
#endif
