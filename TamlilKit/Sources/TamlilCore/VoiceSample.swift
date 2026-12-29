import Foundation

/// A few seconds of a Recording in which one Speaker talks, for the person to hear who that is.
///
/// It is worked out from the Transcript and its Labelling whenever it is shown, and nothing is
/// saved for it.
public struct VoiceSample: Hashable, Sendable {
  /// Where it is in the Recording, in seconds from the start of that.
  public let start: TimeInterval
  public let end: TimeInterval

  /// The words that are heard in it.
  public let text: String

  /// Describe what is said from `start` to `end` as `text`.
  public init(start: TimeInterval, end: TimeInterval, text: String) {
    self.start = start
    self.end = end
    self.text = text
  }
}

/// Choose the Voice Samples of each Speaker from the lines of a Transcript.
///
/// The time of a word is where it was recognized. It began before that and may not be over by
/// then, so by the times alone a Voice Sample would begin and end within a word. What is certain
/// is where a turn begins and ends. Within a turn, it is safe between two words only if there is
/// a pause.
struct VoiceSampleChoice {
  /// The most that one Speaker has.
  private static let largestCount = 3

  /// How long a Voice Sample should be, in seconds. A shorter one is taken only for want of better.
  private static let shortest: TimeInterval = 3
  private static let longest: TimeInterval = 10

  /// How long before it is recognized a word can begin, in seconds, and how long before it does at
  /// least. #42 measured 0.24 s to 1.03 s, and typically 0.44 s.
  private static let greatestLateness: TimeInterval = 1.1
  private static let leastLateness: TimeInterval = 0.2

  /// How long after a turn is over its last word can still be recognized. #42 measured up to 0.1 s.
  private static let lateRecognition: TimeInterval = 0.2

  /// How long after it is recognized a word can go on. A turn that goes on for longer has something
  /// else in it that was not recognized.
  private static let greatestRest: TimeInterval = 1.5

  /// From how far apart two words are recognized there is a pause between them: after the end of a
  /// sentence, and anywhere else, where a long word alone can take almost a second. In
  /// `fixtures/conversation.m4a` every one of the former is silent for a moment, and many a comma
  /// is not. Provisional until #44 has tried it on real meetings.
  private static let pause: TimeInterval = 0.7
  private static let otherPause: TimeInterval = 1.2

  /// Where that moment is: this long after the word before it was recognized, or a little longer if
  /// there is time, and this long before the one after it is.
  private static let restOfWord: TimeInterval = 0.35
  private static let longRestOfWord: TimeInterval = 0.5
  private static let startOfWord: TimeInterval = 0.35

  /// How much silence is kept before and after a turn, since its ends are not exact.
  private static let margin: TimeInterval = 0.15

  /// How many seconds of speech it is worth to begin or to end in a pause.
  private static let worthOfPause: TimeInterval = 3

  /// Words that are not divided: one or, where their times are not known, a whole line.
  private struct Piece {
    /// When the first of them was recognized, and the last.
    let first: TimeInterval
    let last: TimeInterval
    let text: String
  }

  /// One end of a Voice Sample.
  private struct Edge {
    let time: TimeInterval

    /// How likely it is that a word is cut there, from 0 to 1.
    let roughness: Double
  }

  /// One span that could be a Voice Sample.
  private struct Candidate {
    let sample: VoiceSample

    /// Whether it is long enough, begins and ends in silence, and has nobody else in it.
    let isClear: Bool

    /// How good it is, in seconds of speech.
    let worth: TimeInterval
  }

  /// All that was said, in order.
  private let pieces: [Piece]

  /// Where the pieces of each line are, by the voice whose line it is.
  private let lines: [Int: [Range<Int>]]

  /// Choose from these lines of a Transcript, each with its words, in order.
  init(_ parts: [Conversation.Part]) {
    var pieces: [Piece] = []
    var lines: [Int: [Range<Int>]] = [:]
    for part in parts {
      let start = pieces.count
      if part.words.isEmpty {
        pieces.append(Piece(first: part.start, last: max(part.start, part.end), text: part.text))
      } else {
        pieces += part.words.map { Piece(first: $0.start, last: $0.start, text: $0.text) }
      }
      if let voice = part.voice { lines[voice, default: []].append(start..<pieces.count) }
    }
    self.pieces = pieces
    self.lines = lines
  }

  /// Return up to three Voice Samples of the Speaker whose lines are those of `voice`, the clearest
  /// first, and at least one if they have a line.
  ///
  /// They talk in the `turns`, and everybody else in those of the `others`. Each is from another
  /// line, and from another third of the time in which they talk if there is a clear one.
  func samples(
    of voice: Int, turns: [SpeakerTurn], others: [SpeakerTurn]
  ) -> [VoiceSample] {
    let own = Spans(turns)
    let others = Spans(others)
    var left = (lines[voice] ?? []).compactMap { best(in: $0, own: own, others: others) }
    guard let start = left.first?.sample.start, let end = left.map(\.sample.end).max() else {
      return []
    }
    func third(of candidate: Candidate) -> Int {
      min(Int((candidate.sample.start - start) / max(end - start, 1) * 3), 2)
    }

    var chosen: [Candidate] = []
    while chosen.count < Self.largestCount {
      let used = Set(chosen.map(third))
      func rank(_ candidate: Candidate) -> (Int, Int, TimeInterval) {
        (candidate.isClear ? 1 : 0, used.contains(third(of: candidate)) ? 0 : 1, candidate.worth)
      }
      // The first of several as good as each other.
      guard let next = left.indices.max(by: { rank(left[$0]) < rank(left[$1]) }) else { break }
      let candidate = left.remove(at: next)
      // Better one alone than another that is mostly somebody else.
      if chosen.isEmpty || candidate.worth > 0 { chosen.append(candidate) }
    }
    return chosen.map(\.sample)
  }

  /// Return the best Voice Sample there is in one `line`: all of it, or as many whole words as
  /// there is time for.
  private func best(in line: Range<Int>, own: Spans, others: Spans) -> Candidate? {
    let starts = line.map { start(before: $0, own: own, others: others) }
    let ends = line.map { end(after: $0, own: own, others: others) }
    var best: (candidate: Candidate, words: ClosedRange<Int>)?
    for first in line {
      for last in first..<line.upperBound {
        let start = starts[first - line.lowerBound]
        let end = ends[last - line.lowerBound]
        let length = end.time - start.time
        // One piece is never too long, since there is no other way to have it.
        if last > first, length > Self.longest { break }
        let shared = others.length(from: start.time, to: end.time)
        let roughness = start.roughness + end.roughness
        let candidate = Candidate(
          sample: VoiceSample(start: start.time, end: end.time, text: ""),
          isClear: length >= Self.shortest && shared == 0 && roughness == 0,
          worth: length - 2 * shared - Self.worthOfPause * roughness)
        if let other = best?.candidate,
          (other.isClear ? 1 : 0, other.worth) >= (candidate.isClear ? 1 : 0, candidate.worth)
        {
          continue
        }
        best = (candidate, first...last)
      }
    }
    return best.map { best in
      let text = pieces[best.words].map(\.text).joined().trimmingCharacters(in: Word.spaces)
      let sample = best.candidate.sample
      return Candidate(
        sample: VoiceSample(start: sample.start, end: sample.end, text: text),
        isClear: best.candidate.isClear, worth: best.candidate.worth)
    }
  }

  /// Return where to begin for the piece at `index` to be heard from its start, and nothing of the
  /// one before it.
  private func start(before index: Int, own: Spans, others: Spans) -> Edge {
    let word = pieces[index].first
    let before = index > 0 ? pieces[index - 1].last : -.infinity
    // A turn that began before the word before it was recognized began with that one.
    if let turn = own.last(startingBy: word), turn.start > before - Self.lateRecognition,
      turn.start >= word - Self.greatestLateness
    {
      let silence = turn.start - max(own.end(before: turn.start), others.end(before: turn.start))
      return Edge(
        time: max(turn.start - min(max(silence, 0), Self.margin), 0), roughness: 0)
    }
    let time = min(
      max(before + Self.restOfWord, word - Self.greatestLateness), word - Self.startOfWord)
    return Edge(time: max(time, 0), roughness: roughness(before: index))
  }

  /// Return where to end for the piece at `index` to be heard to its end, and nothing of the one
  /// after it.
  private func end(after index: Int, own: Spans, others: Spans) -> Edge {
    let word = pieces[index].last
    let after = index + 1 < pieces.count ? pieces[index + 1].first : .infinity
    if let turn = own.last(startingBy: word - Self.leastLateness),
      turn.end >= word - Self.lateRecognition, turn.end <= word + Self.greatestRest,
      turn.end <= after - Self.leastLateness
    {
      let silence = min(own.start(after: turn.end), others.start(after: turn.end)) - turn.end
      return Edge(time: turn.end + min(silence, Self.margin), roughness: 0)
    }
    // With more room than it mostly needs, if there is a longer pause.
    let time = min(word + Self.longRestOfWord, after - Self.startOfWord)
    return Edge(time: max(time, word), roughness: roughness(before: index + 1))
  }

  /// Return how likely it is that there is no pause before the piece at `index`, by how soon it is
  /// recognized after the one before it.
  private func roughness(before index: Int) -> Double {
    guard index > 0, index < pieces.count else { return 0 }
    let gap = pieces[index].first - pieces[index - 1].last
    let endsSentence = pieces[index - 1].text.last.map { ".?!…".contains($0) } ?? false
    if gap >= (endsSentence ? Self.pause : Self.otherPause) { return 0 }
    return 1 - max(gap, 0) / Self.otherPause
  }
}

/// When any of several voices is heard, in order and without overlaps, to be asked for quickly in
/// hours of speech.
private struct Spans {
  /// How long a silence has to be to come between two of them, in seconds. The two voices of a
  /// merged Speaker may meet in the middle of a word.
  private static let shortestSilence: TimeInterval = 0.3

  private var spans: [(start: TimeInterval, end: TimeInterval)] = []

  init(_ turns: [SpeakerTurn]) {
    for turn in turns.sorted(by: { $0.start < $1.start }) where turn.end > turn.start {
      if let last = spans.last, turn.start < last.end + Self.shortestSilence {
        spans[spans.count - 1].end = max(last.end, turn.end)
      } else {
        spans.append((turn.start, turn.end))
      }
    }
  }

  /// How many of them start by `time`.
  private func count(startingBy time: TimeInterval) -> Int {
    var (low, high) = (0, spans.count)
    while low < high {
      let middle = (low + high) / 2
      if spans[middle].start <= time { low = middle + 1 } else { high = middle }
    }
    return low
  }

  /// Return the last that starts by `time`, whether or not it is over then.
  func last(startingBy time: TimeInterval) -> (start: TimeInterval, end: TimeInterval)? {
    let count = count(startingBy: time)
    return count > 0 ? spans[count - 1] : nil
  }

  /// Return when the last that starts before `time` ends, which may be after it.
  func end(before time: TimeInterval) -> TimeInterval {
    let index = count(startingBy: time.nextDown) - 1
    return index >= 0 ? spans[index].end : -.infinity
  }

  /// Return when somebody is next heard from `time` on, which is `time` if they already are.
  func start(after time: TimeInterval) -> TimeInterval {
    let count = count(startingBy: time)
    if count > 0, spans[count - 1].end > time { return time }
    return count < spans.count ? spans[count].start : .infinity
  }

  /// Return for how many seconds they are heard from `start` to `end`.
  func length(from start: TimeInterval, to end: TimeInterval) -> TimeInterval {
    var length: TimeInterval = 0
    var index = max(count(startingBy: start) - 1, 0)
    while index < spans.count, spans[index].start < end {
      length += max(min(spans[index].end, end) - max(spans[index].start, start), 0)
      index += 1
    }
    return length
  }
}
