import Foundation

/// Work out who has the word when, from turns that may overlap.
///
/// Whoever talks has it for as long as they go on, whatever others say meanwhile, and the next
/// has it from where they carry on alone. This is what the lines of a Transcript go by, so that
/// cross talk leaves them whole.
struct Conversation {
  /// The shortest change of Speaker that counts, in seconds: how long somebody has to talk alone
  /// for a line of their own. It is also the longest pause of one who is still taken to go on.
  ///
  /// It is just below the shorter of the two one-word answers in `fixtures/conversation.m4a`,
  /// "סגור" with 0.55 s and "בדקתי" with 0.73 s, and above most scraps of a voice that the
  /// speaker models hear by mistake. Anything up to 0.7 s gives that Recording the same lines, and
  /// more joins "בדקתי" to the question before it. It is provisional until #44 has tried it on
  /// real meetings.
  static let shortestChange: TimeInterval = 0.5

  /// How long after the end of a turn its last word may still be timed. #42 measured up to
  /// 0.1 s, and that the first word of the next Speaker comes at least 0.24 s after they start.
  static let lateness: TimeInterval = 0.2

  /// A span in which one voice has the word. No two overlap.
  private struct Hold {
    let voice: Int
    let start: TimeInterval
    var end: TimeInterval

    /// The time from which on a recognized word is theirs.
    ///
    /// Words are timed late. If they began in a pause, as most do, their own start tells their
    /// words from those before. If they were talking over another, it is when that one's last
    /// word has surely come.
    let firstWord: TimeInterval

    /// How far `time` is from it in seconds, which is 0 within it.
    func distance(to time: TimeInterval) -> TimeInterval { max(start - time, time - end, 0) }
  }

  /// Everybody who has the word, however briefly, in order.
  private let holds: [Hold]

  /// The same without those who say too little for a line, and with each only where it passes
  /// to them from another.
  private let changes: [Hold]

  /// Work it out from the `turns` of a Labelling, which are in the order they start. A voice that
  /// is merged counts as the one that `leads` says.
  init(_ turns: [SpeakerTurn], leads: [Int: Int] = [:]) {
    var holds: [Hold] = []
    for turn in Self.joined(turns) {
      let voice = leads[turn.voice] ?? turn.voice
      let end = holds.last?.end ?? -.infinity
      // All of it was said while another went on.
      if turn.end <= end { continue }
      // Two who are merged, with nobody in between. Whoever answers there keeps their line, which
      // is why only what one voice says was joined before.
      if voice == holds.last?.voice, turn.start - end < Self.shortestChange {
        holds[holds.count - 1].end = turn.end
        continue
      }
      holds.append(
        Hold(
          voice: voice, start: max(turn.start, end), end: turn.end,
          firstWord: turn.start < end ? end + Self.lateness : turn.start))
    }
    self.holds = holds

    var changes: [Hold] = []
    for hold in holds where hold.end - hold.start >= Self.shortestChange {
      if hold.voice != changes.last?.voice { changes.append(hold) }
    }
    self.changes = changes
  }

  /// Join the turns of each voice across its short pauses, in the order they start.
  private static func joined(_ turns: [SpeakerTurn]) -> [SpeakerTurn] {
    var joined: [SpeakerTurn] = []
    var latest: [Int: Int] = [:]
    for turn in turns {
      if let index = latest[turn.voice], turn.start - joined[index].end < shortestChange {
        let before = joined[index]
        joined[index] = SpeakerTurn(
          start: before.start, end: max(before.end, turn.end), voice: turn.voice)
      } else {
        latest[turn.voice] = joined.count
        joined.append(turn)
      }
    }
    return joined
  }

  /// Return the place of the first of `holds` that `isReached`, as are all after it, or their count
  /// if none is.
  ///
  /// It is found by halving, since they are in order, and hours of speech have thousands of them.
  private static func firstPlace(in holds: [Hold], where isReached: (Hold) -> Bool) -> Int {
    var (first, last) = (0, holds.count)
    while first < last {
      let middle = (first + last) / 2
      if isReached(holds[middle]) { last = middle } else { first = middle + 1 }
    }
    return first
  }

  /// Return the voice that has the word for most of the time from `start` to `end`.
  ///
  /// Where nobody was heard it is the voice that was heard closest by, since somebody did speak
  /// the words. It is `nil` only if nobody was heard in the whole Recording.
  func voice(from start: TimeInterval, to end: TimeInterval) -> Int? {
    let first = Self.firstPlace(in: holds) { $0.end > start }
    var lengths: [Int: TimeInterval] = [:]
    for hold in holds[first...] {
      // None of the others reaches into it.
      if hold.start >= end { break }
      let length = min(hold.end, end) - max(hold.start, start)
      if length > 0 { lengths[hold.voice, default: 0] += length }
    }
    if let longest = lengths.values.max() {
      // Of two that have it equally long, the one who began.
      return holds[first...].first { lengths[$0.voice] == longest }?.voice
    }
    let middle = (start + end) / 2
    // Either the last that is over or the next.
    return holds[max(first - 1, 0)...].prefix(2)
      .min { $0.distance(to: middle) < $1.distance(to: middle) }?.voice
  }

  /// A part of a Segment that is a line of its own: whole words, from `start` on.
  struct Part {
    let start: TimeInterval

    /// Where the next begins, or the Segment ends.
    var end: TimeInterval

    let voice: Int?
    var text: String

    /// The words of the text, or none if their times are not known.
    var words: [Word]
  }

  /// Divide `segment` before every word at which another has the word, into at least one part.
  ///
  /// The parts put together are exactly its text. It stays whole if the times of its words are
  /// not known.
  func parts(of segment: Segment) -> [Part] {
    var pieces: [(start: TimeInterval, text: String, words: [Word])] = []
    var lastWord = segment.start
    // The first change that the words so far have not reached.
    var next = Self.firstPlace(in: changes) { $0.firstWord > segment.start }
    for word in segment.words ?? [] {
      let reached = next
      while next < changes.count, changes[next].firstWord <= word.start { next += 1 }
      if pieces.isEmpty {
        pieces.append((segment.start, word.text, [word]))
      } else if next > reached {
        // Where they start, since their first word is timed late. Never before a word that
        // stands in the line above.
        pieces.append((max(changes[next - 1].start, lastWord), word.text, [word]))
      } else {
        pieces[pieces.count - 1].text += word.text
        pieces[pieces.count - 1].words.append(word)
      }
      lastWord = word.start
    }
    // Which it is by how a Segment is made, but a file could say anything.
    if pieces.map(\.text).joined() != segment.text {
      pieces = [(segment.start, segment.text, [])]
    }

    var parts: [Part] = []
    for (index, piece) in pieces.enumerated() {
      let end = index + 1 < pieces.count ? pieces[index + 1].start : segment.end
      let voice = voice(from: piece.start, to: end)
      if let last = parts.last, last.voice == voice {
        parts[parts.count - 1].text += piece.text
        parts[parts.count - 1].words += piece.words
        parts[parts.count - 1].end = end
      } else {
        parts.append(
          Part(start: piece.start, end: end, voice: voice, text: piece.text, words: piece.words))
      }
    }
    return parts
  }
}
