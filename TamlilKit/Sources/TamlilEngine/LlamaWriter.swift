#if os(iOS)
import Foundation
internal import llama
import TamlilCore

/// Write Summaries with a Gemma 4 model that llama.cpp runs.
///
/// The model is loaded when it is first needed, and stays in memory until `release()`.
///
/// It runs on the GPU for as long as the system allows. An iPhone refuses that to an app in the
/// background, where a Summary goes on and where the Action does all its work, so the model
/// then carries on from the same word on the CPU, which is slower. The next text is read on the
/// GPU again if the app is back by then. On the CPU a `ReadingPace` decides how large a Batch
/// of the text to read at a time, since how long a Batch takes is only learned by reading one.
public actor LlamaWriter: SummaryWriter {
  /// Why nothing could be written, where the person is told no more than that.
  fileprivate enum EngineError: Error {
    /// llama.cpp gave up on a text, with this code.
    case notDecoded(Int32)
    /// The text has more tokens than can be read at once.
    case tooLong
  }

  /// How many tokens are read and written at once, and how many of those are kept for
  /// writing, as in `scripts/compare-summaries.py`.
  private static let context = 8192
  private static let roomToWrite = 2048

  public nonisolated let model: ModelID
  public nonisolated let templates: SummaryTemplates

  private let file: URL
  private let mayUseGPU: @MainActor @Sendable () -> Bool
  private var loaded: LoadedModel?

  /// How large a Batch to read on the CPU. It is kept between texts, so that the parts of a
  /// long Transcript are not each read slowly at first while the phone's speed is learned
  /// again.
  private var pace = ReadingPace(upTo: LoadedModel.batch)

  /// Write by `templates` with the model in `file`, which `model` identifies. `mayUseGPU` tells
  /// whether the app is where the system lets it use the GPU.
  public init(
    model: ModelID, file: URL, templates: SummaryTemplates,
    mayUseGPU: @escaping @MainActor @Sendable () -> Bool
  ) {
    self.model = model
    self.file = file
    self.templates = templates
    #if targetEnvironment(simulator)
      // The simulator's Metal lacks what llama.cpp needs.
      self.mayUseGPU = { false }
    #else
      self.mayUseGPU = mayUseGPU
    #endif
  }

  public func release() { loaded = nil }

  public func canRead(_ request: SummaryRequest) async throws -> Bool {
    let model = try load(usesGPU: await mayUseGPU())
    let tokens = try model.tokens(of: Self.turn(asking: request.prompt))
    return tokens.count + Self.roomToWrite <= Self.context
  }

  public func write(
    _ request: SummaryRequest, following report: @escaping @Sendable (WriterUpdate) -> Void
  ) async throws -> String {
    let usesGPU = await mayUseGPU()
    if usesGPU, loaded?.usesGPU == false { loaded = nil }
    let prompt = try load(usesGPU: usesGPU).tokens(of: Self.turn(asking: request.prompt))
    guard prompt.count + Self.roomToWrite <= Self.context else { throw EngineError.tooLong }
    var written = Written()
    do {
      try write(after: prompt, into: &written, with: load(usesGPU: usesGPU), following: report)
    } catch EngineError.notDecoded where loaded?.usesGPU == true {
      // The GPU is only found to have failed once the next token was drawn, from nothing.
      written.removeLast()
      // Let go first, or both would be in memory.
      loaded = nil
      try write(after: prompt, into: &written, with: load(usesGPU: false), following: report)
    }
    return written.text
  }

  /// Return `prompt` as Gemma 4 expects to be asked, for an answer without thinking first.
  ///
  /// It restates the template in the model's file, which only a Jinja engine can fill in.
  private static func turn(asking prompt: String) -> String {
    let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    return "<|turn>user\n\(prompt)<turn|>\n<|turn>model\n"
  }

  /// Return the model that is in memory, or load it to run on the GPU if `usesGPU`.
  private func load(usesGPU: Bool) throws -> LoadedModel {
    if let loaded { return loaded }
    let model = try LoadedModel(file: file, context: Self.context, usesGPU: usesGPU)
    loaded = model
    return model
  }

  /// Read `prompt` and what is `written` already with `model`, and write the rest.
  private func write(
    after prompt: [llama_token], into written: inout Written, with model: LoadedModel,
    following report: (WriterUpdate) -> Void
  ) throws {
    model.startOver()
    let tokens = prompt + written.tokens
    var read = 0
    // A batch at a time, to tell how far it is and to stop soon after being cancelled.
    while read < tokens.count {
      try Task.checkCancellation()
      let most = model.usesGPU ? LoadedModel.batch : pace.next
      let batch = Array(tokens[read..<min(read + most, tokens.count)])
      let started = ContinuousClock.now
      try model.decode(batch)
      // Only on the GPU is a Batch of any size quick enough that its size need not be learned,
      // and there the model's own room is the only limit.
      if !model.usesGPU { pace.measure(batch.count, took: ContinuousClock.now - started) }
      read += batch.count
      report(
        WriterUpdate(fractionRead: Double(read) / Double(tokens.count), text: written.text))
    }

    while written.tokens.count < Self.roomToWrite {
      try Task.checkCancellation()
      let token = model.next()
      written.append(token, model.bytes(of: token))
      // The last one too, since only this tells whether it was drawn from anything.
      try model.decode([token])
      guard !model.isEnd(token) else { return }
      report(WriterUpdate(fractionRead: 1, text: written.text))
    }
  }
}

/// Hold what a model has written so far.
private struct Written {
  private(set) var tokens: [llama_token] = []

  /// Those of each token, because one may end in the middle of a letter.
  private var bytes: [[UInt8]] = []

  mutating func append(_ token: llama_token, _ bytes: [UInt8]) {
    tokens.append(token)
    self.bytes.append(bytes)
  }

  mutating func removeLast() {
    _ = tokens.popLast()
    _ = bytes.popLast()
  }

  /// All of it, without the letter at its end that is only partly there.
  var text: String {
    var text = String(decoding: bytes.joined(), as: UTF8.self)
    while text.last == "\u{FFFD}" { text.removeLast() }
    return text
  }
}

/// Hold a model in memory, with the room for one text.
private final class LoadedModel {
  /// The largest Batch the model is loaded to take at once. On the CPU `ReadingPace` chooses
  /// how much of it to use, since there a whole Batch may outlast the background task
  /// (#102, #155).
  static let batch = 512

  /// Whether it runs on the GPU, as far as it was asked to.
  let usesGPU: Bool

  private let model: OpaquePointer
  private let context: OpaquePointer
  private let vocabulary: OpaquePointer
  private let sampler: UnsafeMutablePointer<llama_sampler>

  /// Load the model in `file`, with room for `context` tokens.
  ///
  /// - Throws: `SummaryFailure.modelNotLoaded` if llama.cpp refuses the file, or if there is
  ///   too little memory.
  init(file: URL, context size: Int, usesGPU: Bool) throws {
    self.usesGPU = usesGPU
    llama_backend_init()
    var options = llama_model_default_params()
    // Used where it lies on disk, for iOS to count little of it against the app.
    options.load_mode = LLAMA_LOAD_MODE_MMAP
    // Otherwise it is rearranged for the CPU, in a copy that is all in memory.
    options.use_extra_bufts = usesGPU
    // A list of none, since without a list llama.cpp takes every GPU there is.
    var noDevices: [ggml_backend_dev_t?] = [nil]
    let loaded = noDevices.withUnsafeMutableBufferPointer { list in
      if !usesGPU { options.devices = list.baseAddress }
      return llama_model_load_from_file(file.path, options)
    }
    guard let model = loaded else { throw SummaryFailure.modelNotLoaded }

    var room = llama_context_default_params()
    room.n_ctx = UInt32(size)
    room.n_batch = UInt32(Self.batch)
    room.n_ubatch = UInt32(Self.batch)
    room.n_seq_max = 1
    // Its threads wait for each other without sleeping, so one more than there are cores for
    // holds up all the others. Four is llama.cpp's own default, which an iPhone has cores for.
    let threads = Int32(min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 1)))
    (room.n_threads, room.n_threads_batch) = (threads, threads)
    guard let context = llama_init_from_model(model, room) else {
      llama_model_free(model)
      throw SummaryFailure.modelNotLoaded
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

  /// Choose what comes next.
  func next() -> llama_token { llama_sampler_sample(sampler, context, -1) }

  /// Whether the model writes `token` when it is done, and not as a part of the text.
  func isEnd(_ token: llama_token) -> Bool { llama_vocab_is_eog(vocabulary, token) }

  func bytes(of token: llama_token) -> [UInt8] {
    var buffer = [CChar](repeating: 0, count: 256)
    let count = llama_token_to_piece(vocabulary, token, &buffer, Int32(buffer.count), 0, false)
    return buffer.prefix(max(0, Int(count))).map { UInt8(bitPattern: $0) }
  }
}
#endif
