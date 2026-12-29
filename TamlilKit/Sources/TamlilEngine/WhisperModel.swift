#if os(iOS)
import Foundation
import TamlilCore
import WhisperBridge

/// Recognize speech with a Whisper model that whisper.cpp runs.
///
/// It is in memory for as long as this is there.
///
/// It runs on the GPU for as long as the system allows. An iPhone refuses that to an app in the
/// background, where a Transcription goes on and where the Action does all its work, so the
/// model then carries on on the CPU, which is slower. It hears the stretch again that it was at,
/// and is back on the GPU for the next one if the app is by then.
///
/// The conformance to `Sendable` is unchecked because the engine's handles are opaque pointers.
/// It holds because they are used only while holding `lock`.
final class WhisperModel: Recognizer, @unchecked Sendable {
  private let weights: URL
  private let mayUseGPU: @Sendable () -> Bool
  private let lock = NSLock()

  private var context: Context?

  /// What tells where somebody speaks.
  private let voices: OpaquePointer

  /// Whether the GPU failed though the system allows it, as when it is short of memory.
  private var hasGPUFailed = false

  /// Load the model in the file `weights`, with the one in `voices` that tells where somebody
  /// speaks. `mayUseGPU` tells whether the app is where the system lets it use the GPU, and is
  /// called from anywhere.
  ///
  /// - Throws: `TranscriptionFailure.modelFailed` if whisper.cpp refuses a file, or if there is
  ///   too little memory.
  init(
    weights: URL, voices: URL, mayUseGPU: @escaping @Sendable () -> Bool
  ) throws {
    guard let voices = bridge_load_voices(voices.path) else {
      throw TranscriptionFailure.modelFailed
    }
    self.voices = voices
    self.weights = weights
    #if targetEnvironment(simulator)
      // The simulator's Metal lacks what whisper.cpp needs.
      self.mayUseGPU = { false }
    #else
      self.mayUseGPU = mayUseGPU
    #endif
    _ = try load()
  }

  deinit { bridge_free_voices(voices) }

  /// Start recognizing one Recording. The `words` are left out: whisper.cpp takes a text that came
  /// before and no list, and would go on in the manner of that.
  func makeStream(helpedBy words: [String]) -> WhisperStream { WhisperStream(model: self) }

  /// Say where somebody speaks in `samples`, in seconds.
  fileprivate func speech(in samples: [Float]) throws -> [ClosedRange<TimeInterval>] {
    try lock.withLock {
      guard let found = bridge_find_speech(voices, samples, Int32(samples.count)) else {
        throw TranscriptionFailure.modelFailed
      }
      defer { bridge_free_speech(found) }
      return (0..<bridge_speech_count(found)).map { index in
        // They are in hundredths of a second.
        let start = bridge_speech_start(found, index) / 100
        let end = bridge_speech_end(found, index) / 100
        return start...max(start, end)
      }
    }
  }

  /// Return the Segments that are spoken in `samples`, which begin `offset` seconds into the
  /// Recording. `advance` is told how much of it is done, from 0 to 1, now and then.
  fileprivate func hear(
    _ samples: [Float], at offset: TimeInterval, advance: (Double) -> Void
  ) throws -> [Segment] {
    try lock.withLock {
      while true {
        let context = try load()
        let isDone = try context.hear(samples, advance: advance)
        // What the GPU was refused may not have been noticed, so its work does not count if
        // the app has left the foreground since.
        if isDone, !context.usesGPU || mayUseGPU() { return context.segments(at: offset) }
        guard context.usesGPU else { throw TranscriptionFailure.modelFailed }
        if mayUseGPU() { hasGPUFailed = true }
      }
    }
  }

  /// Return the model where it can run now, moving it there if it is not. The caller holds the
  /// lock, unless nobody else knows of this yet.
  private func load() throws -> Context {
    let usesGPU = mayUseGPU() && !hasGPUFailed
    if let context, context.usesGPU == usesGPU { return context }
    // Let go first, or both would be in memory.
    context = nil
    if let loaded = Context(weights: weights, usesGPU: usesGPU) {
      context = loaded
      return loaded
    }
    guard usesGPU else { throw TranscriptionFailure.modelFailed }
    if mayUseGPU() { hasGPUFailed = true }
    guard let loaded = Context(weights: weights, usesGPU: false) else {
      throw TranscriptionFailure.modelFailed
    }
    context = loaded
    return loaded
  }
}

/// Hold the model in memory, for the GPU or the CPU.
private final class Context {
  /// How many ways to go on are weighed at each word, as in ivrit.ai's benchmark.
  private static let beams: Int32 = 5

  let usesGPU: Bool
  private let context: OpaquePointer

  init?(weights: URL, usesGPU: Bool) {
    guard let context = bridge_load_whisper(weights.path, usesGPU) else { return nil }
    self.context = context
    self.usesGPU = usesGPU
  }

  deinit { bridge_free_whisper(context) }

  /// Recognize what is said in `samples`, of up to half a minute, and return whether that could
  /// be done. `advance` is told how much of it is done, from 0 to 1, now and then.
  ///
  /// - Throws: `CancellationError` when the task was cancelled.
  func hear(_ samples: [Float], advance: (Double) -> Void) throws -> Bool {
    try withoutActuallyEscaping(advance) { advance in
      try withUnsafeCurrentTask { task in
        let watch = Watch(task: task, advance: advance)
        let isDone = withExtendedLifetime(watch) { hear(samples, watchedBy: watch) }
        if watch.isCancelled { throw CancellationError() }
        return isDone
      }
    }
  }

  private func hear(_ samples: [Float], watchedBy watch: Watch) -> Bool {
    // One more than there are cores for would hold up all the others, as in `LlamaWriter`.
    let threads = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount - 1))
    return bridge_hear(
      context, samples, Int32(samples.count), Self.beams, Int32(threads),
      { Unmanaged<Watch>.fromOpaque($0!).takeUnretainedValue().stops() },
      Unmanaged.passUnretained(watch).toOpaque())
  }

  /// The Segments that were recognized last, in audio that begins `offset` seconds into the
  /// Recording.
  func segments(at offset: TimeInterval) -> [Segment] {
    (0..<bridge_segment_count(context)).compactMap { index in
      let start = seconds(bridge_segment_start(context, index))
      let end = max(start, seconds(bridge_segment_end(context, index)))
      var tokens: [String] = []
      var times: [TimeInterval] = []
      for place in 0..<bridge_token_count(context, index) {
        var time: Int64 = 0
        guard let text = bridge_token(context, index, place, &time) else { continue }
        // Half of a letter is put right in the text and not here, where only spaces count.
        tokens.append(String(cString: text))
        times.append(min(max(seconds(time), times.last ?? start), end))
      }
      guard let text = bridge_segment_text(context, index),
        let segment = Segment(
          text: String(cString: text), tokens: tokens, tokenTimes: times, offset: offset)
      else { return nil }
      return Segment(
        start: offset + start, end: offset + end, text: segment.text, words: segment.words)
    }
  }

  /// Turn hundredths of a second into seconds.
  private func seconds(_ time: Int64) -> TimeInterval { TimeInterval(time) / 100 }
}

/// Watch over the recognition of one stretch: whether it is to stop, and how far it is.
private final class Watch {
  /// How many steps are half of the work, roughly. How many there will be is not known, since
  /// that depends on how much is said.
  private static let halfway = 1500.0

  private(set) var isCancelled = false

  private let task: UnsafeCurrentTask?
  private let advance: (Double) -> Void
  private var steps = 0.0
  private var lastReport = ContinuousClock.now

  init(task: UnsafeCurrentTask?, advance: @escaping (Double) -> Void) {
    self.task = task
    self.advance = advance
  }

  /// Say whether whisper.cpp has to stop. It asks before each step, on the thread that called
  /// it.
  func stops() -> Bool {
    if task?.isCancelled == true { isCancelled = true }
    steps += 1
    if lastReport.duration(to: .now) > .milliseconds(250) {
      lastReport = .now
      advance(steps / (steps + Self.halfway))
    }
    return isCancelled
  }
}

/// Recognize the speech of one Recording with a Whisper model, up to half a minute at a time.
///
/// A stream is not `Sendable`: one Transcription owns it from start to end.
final class WhisperStream: RecognizerStream {
  private let model: WhisperModel

  /// The audio that was taken in and is not dealt with yet.
  private var gathered: [Float] = []

  /// How many samples were dealt with before that.
  private var position = 0

  private var segments: [Segment] = []

  fileprivate init(model: WhisperModel) { self.model = model }

  var unheard: Int { gathered.count }

  var liveText: LiveText { LiveText(segments: segments) }

  func accept(_ block: Block, advance: (Int) -> Void) throws {
    gathered += block.samples
    while gathered.count >= Self.samples(in: HearingPlan.longest) {
      try hearNext(isEnd: false, advance: advance)
    }
  }

  func finish(advance: (Int) -> Void) throws -> [Segment] {
    while !gathered.isEmpty { try hearNext(isEnd: true, advance: advance) }
    return segments
  }

  /// Deal with some of what was gathered, which is all there is if `isEnd`.
  private func hearNext(isEnd: Bool, advance: (Int) -> Void) throws {
    try Task.checkCancellation()
    let longest = Self.samples(in: HearingPlan.longest)
    let audio = Array(gathered.prefix(longest))
    let isLast = isEnd && gathered.count <= longest
    let speech = try model.speech(in: audio)
    let length = TimeInterval(audio.count) / TimeInterval(Block.sampleRate)
    switch HearingPlan.next(speech: speech, length: length, isEnd: isLast) {
    case .skip(let time):
      drop(isLast ? audio.count : Self.samples(in: time))
    case .hear(let stretch):
      let start = min(Self.samples(in: stretch.lowerBound), audio.count)
      let end = min(Self.samples(in: stretch.upperBound), audio.count)
      let offset = TimeInterval(position) / TimeInterval(Block.sampleRate)
      let total = gathered.count
      let heard = try model.hear(
        Array(audio[start..<end]), at: offset + stretch.lowerBound
      ) { share in
        advance(total - Int(Double(end) * share))
      }
      segments += heard
      let next = HearingPlan.resumption(
        after: stretch, lastWord: heard.last.map { $0.end - offset }, speech: speech)
      // Behind the last words of a Recording there is nothing to hear.
      drop(isLast && next == stretch.upperBound ? audio.count : Self.samples(in: next))
    }
  }

  private func drop(_ count: Int) {
    // At least a little, to come to an end in any case.
    let count = min(max(count, Block.sampleRate / 10), gathered.count)
    gathered.removeFirst(count)
    position += count
  }

  private static func samples(in time: TimeInterval) -> Int {
    Int(time * TimeInterval(Block.sampleRate))
  }
}
#endif
