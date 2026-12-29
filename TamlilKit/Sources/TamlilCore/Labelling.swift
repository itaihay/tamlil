import Foundation

/// Hold what one Speaker Detection found in a Recording, for one Transcript of it.
///
/// It is kept beside the Transcript and never changes it (ADR 0005). What was detected is kept as
/// it was heard, and which line is whose is worked out when the Transcript is shown. What the
/// person says of the Speakers since is kept apart from that, so that it can be taken back.
public struct Labelling: Equatable, Sendable {
  /// The models that heard it. A Transcript has at most one Labelling for each pair.
  public let models: SpeakerModels

  /// What was heard in each Stretch, before the voices of all of them were grouped into Speakers.
  /// Its times are from the start of the Recording. `nil` in one from before that was kept.
  ///
  /// It is kept for the Speakers to be worked out again with another number of them, and is never
  /// a part of what is shared or exported.
  let stretches: [StretchVoices]?

  /// Who talks when, in seconds from the start of the Recording, in the order they start.
  public let turns: [SpeakerTurn]

  /// How many Speakers there are at most, because the person said so, or `nil` for Automatic.
  public internal(set) var speakerLimit: Int?

  /// What the person can choose for that.
  public static let speakerLimits = 2...VoiceMatching.mostSpeakers

  /// The Speakers that Automatic found, with what the person says of them.
  struct AutomaticSpeakers: Equatable {
    let turns: [SpeakerTurn]
    let names: [Int: String]
    let merges: [Merge]
  }

  /// Those Speakers while a number is chosen, for them to come back as they were. They are kept
  /// and not worked out again, or a later version that groups the voices differently could give a
  /// name to somebody else.
  var automatic: AutomaticSpeakers?

  /// The voices whose own name was given while a number was chosen. The other names were
  /// given on Automatic, which has them still.
  var namedSince: Set<Int> = []

  /// What the person calls the Speakers they gave a name to, by the voice of each. Two may have
  /// the same name, and are two all the same.
  ///
  /// These are the names of the Speakers as they were detected, which a Merge leaves as they are.
  /// What a Speaker is called now is what `name(of:)` returns.
  public private(set) var names: [Int: String]

  /// Several voices that are one Speaker, because the person said so.
  ///
  /// It is a list of voices and not of the steps that led to it, so that any of them can be
  /// taken out again, in any order.
  public struct Merge: Equatable, Sendable {
    /// At least two voices. The Speaker has the name of the first of them that has one.
    public fileprivate(set) var voices: [Int]

    /// What the person has called the Speaker since voices were merged, noted for each voice that
    /// was a part of it then, in place of the voice's own name. An empty one takes that away.
    ///
    /// It is noted for each so that the name stays with those who are left when one is separated,
    /// and is gone with the last of them.
    public fileprivate(set) var names: [Int: String]

    /// Take `voices` for one Speaker, who was given these `names` since.
    public init(voices: [Int], names: [Int: String] = [:]) {
      self.voices = voices
      self.names = names
    }
  }

  /// The Merges the person made and did not take back. No voice is in two of them.
  public private(set) var merges: [Merge]

  /// Hold the `turns` that `models` heard, in any order, and the `names` and `merges` that the
  /// person made of them since. They were worked out from the `stretches`, if those are known.
  public init(
    models: SpeakerModels, turns: [SpeakerTurn], names: [Int: String] = [:], merges: [Merge] = [],
    stretches: [StretchVoices]? = nil
  ) {
    self.models = models
    self.stretches = stretches
    self.names = names
    self.merges = merges
    self.turns = turns.sorted { ($0.start, $0.end, $0.voice) < ($1.start, $1.end, $1.voice) }
  }

  /// Call the Speaker who is `voice` what the person `typed`, or by their number again if that
  /// is blank.
  ///
  /// It becomes one line without spaces around it, since it stands in a line of the Transcript,
  /// and a name that is pasted may have line breaks in it.
  ///
  /// The name of a merged Speaker is theirs only while they are merged: what each voice was called
  /// before is kept beneath it, for `separate(_:)` to bring back.
  public mutating func name(_ voice: Int, _ typed: String) {
    let name = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    // Otherwise a name that one of them brought with them would stay when they are separated.
    if name == self.name(of: voice) ?? "" { return }
    if let index = mergeIndex(of: voice) {
      for voice in merges[index].voices { merges[index].names[voice] = name }
    } else {
      names[voice] = name.isEmpty ? nil : name
      if speakerLimit != nil, !name.isEmpty {
        namedSince.insert(voice)
      } else {
        namedSince.remove(voice)
      }
    }
  }

  /// Return what the person calls the Speaker who is `voice`, or is merged with it, or `nil` if
  /// they go by their number.
  public func name(of voice: Int) -> String? {
    guard let index = mergeIndex(of: voice) else { return names[voice] }
    let merge = merges[index]
    return merge.voices.lazy.compactMap { merge.names[$0] ?? names[$0] }.first { !$0.isEmpty }
  }

  /// Whether the Speaker who is `voice` has a name that was given while a number was chosen.
  private func isNamedSince(_ voice: Int) -> Bool {
    guard let index = mergeIndex(of: voice) else { return namedSince.contains(voice) }
    let merge = merges[index]
    let named = merge.voices.first { !(merge.names[$0] ?? names[$0] ?? "").isEmpty }
    // A Merge does not outlast the number it was made on, and neither does a name given to it.
    return named.map { merge.names[$0] != nil || namedSince.contains($0) } ?? false
  }

  /// Take two Speakers of its lines for the same person, whichever of them is `one`.
  ///
  /// The one with the lower number keeps their name, and has the other's if they have none. Either
  /// may be merged already, and then all of them are one.
  public mutating func merge(_ one: Speaker, with other: Speaker) {
    let (kept, added) = one.number <= other.number ? (one, other) : (other, one)
    if voices(of: kept.voice).contains(added.voice) { return }
    var merged = Merge(voices: [])
    for voice in [kept.voice, added.voice] {
      if let index = mergeIndex(of: voice) {
        let former = merges.remove(at: index)
        merged.voices += former.voices
        merged.names.merge(former.names) { $1 }
      } else {
        merged.voices.append(voice)
      }
    }
    merges.append(merged)
  }

  /// Take `voice` out of the Merge it is in, for it to be the Speaker it was detected as, with
  /// the name it had. The others stay merged, unless only one is left.
  public mutating func separate(_ voice: Int) {
    guard let index = mergeIndex(of: voice) else { return }
    merges[index].voices.removeAll { $0 == voice }
    merges[index].names[voice] = nil
    if merges[index].voices.count < 2 { merges.remove(at: index) }
  }

  /// Return every voice of the Speaker who is `voice`: that one alone, or all it is merged with.
  public func voices(of voice: Int) -> [Int] {
    mergeIndex(of: voice).map { merges[$0].voices } ?? [voice]
  }

  /// Return all turns of the Speaker who is `voice`, in the order they start, also those of the
  /// voices it is merged with.
  public func turns(of voice: Int) -> [SpeakerTurn] {
    let voices = voices(of: voice)
    return turns.filter { voices.contains($0.voice) }
  }

  /// The same without its Merges: every Speaker as they were detected, with their own name.
  public var separated: Labelling {
    var separated = self
    separated.merges = []
    return separated
  }

  private func mergeIndex(of voice: Int) -> Int? {
    merges.firstIndex { $0.voices.contains(voice) }
  }

  /// Whether the same Speakers were found as in `other`, so that a voice is the same one in both.
  /// They are others once a number is chosen that changes who is who.
  public func isSameDetection(as other: Labelling) -> Bool {
    models == other.models && turns == other.turns
  }

  /// Whether the same was heard as in `other`, whatever number of Speakers is chosen in either.
  func heardTheSame(as other: Labelling) -> Bool {
    guard models == other.models else { return false }
    if let stretches, stretches == other.stretches { return true }
    return (automatic?.turns ?? turns) == (other.automatic?.turns ?? other.turns)
  }

  // MARK: - The number of Speakers

  /// Whether the number of Speakers can be chosen, for which it has to be known what each voice
  /// sounds like.
  public var canLimitSpeakers: Bool { stretches != nil }

  /// Take the voices for `limit` Speakers at most, one of `speakerLimits`, or for as many as
  /// Automatic found if it is `nil`.
  ///
  /// The names follow the Speakers, and the Merges are gone. Automatic brings back its own Speakers
  /// with their names and Merges, and a name that was given meanwhile goes to one who has none.
  public mutating func limitSpeakers(to limit: Int?) {
    guard let stretches, limit != speakerLimit else { return }
    let automatic =
      automatic ?? AutomaticSpeakers(turns: turns, names: names, merges: merges)
    guard let limit else {
      var changed = Labelling(
        models: models, turns: automatic.turns, names: automatic.names, merges: automatic.merges,
        stretches: stretches)
      for (voice, former) in changed.namesakes(in: self, where: isNamedSince)
      where changed.name(of: voice) == nil {
        changed.name(voice, name(of: former) ?? "")
      }
      self = changed
      return
    }

    guard Self.speakerLimits.contains(limit) else { return }
    // Nobody is split to make up the number.
    let isEnough = Set(automatic.turns.map(\.voice)).count <= limit
    var changed = Labelling(
      models: models,
      turns: isEnough ? automatic.turns : VoiceMatching.turns(in: stretches, atMost: limit),
      stretches: stretches)
    changed.speakerLimit = limit
    changed.automatic = automatic
    for (voice, former) in changed.namesakes(in: self) {
      changed.names[voice] = name(of: former)
      if isNamedSince(former) { changed.namedSince.insert(voice) }
    }
    self = changed
  }

  /// Give the Speakers the names they have in `former`, which was heard in the same Recording
  /// before. Its Merges stay behind.
  mutating func takeNames(from former: Labelling) {
    for (voice, namesake) in namesakes(in: former) { names[voice] = former.name(of: namesake) }
  }

  /// Return whose name in `former` each Speaker here is to have, as a voice there for one voice of
  /// each here who is to have any. Both are of the same Recording.
  ///
  /// A name goes to whoever has most of the speech of the one who had it. Where several meet it is
  /// that of whoever talks the most. Only the names of those of whom `isFollowed` is true go
  /// anywhere.
  func namesakes(
    in former: Labelling, where isFollowed: (Int) -> Bool = { _ in true }
  ) -> [Int: Int] {
    var speech: [Int: TimeInterval] = [:]
    for turn in former.turns {
      speech[former.voices(of: turn.voice)[0], default: 0] += turn.end - turn.start
    }
    let named = speech.filter { former.name(of: $0.key) != nil && isFollowed($0.key) }
      .sorted { ($0.value, $1.key) > ($1.value, $0.key) }

    var namesakes: [Int: Int] = [:]
    for (voice, _) in named {
      if let heir = self.voice(withMostOf: former.turns(of: voice)), namesakes[heir] == nil {
        namesakes[heir] = voice
      }
    }
    return namesakes
  }

  /// Return the first voice of the Speaker who talks for most of the time that `speech` takes, or
  /// `nil` if nobody does. `speech` is in the order it starts.
  ///
  /// Whoever only says something while others go on shares all of it with them. Of several who
  /// have it equally, it is the one whose turns are most like those of `speech`.
  private func voice(withMostOf speech: [SpeakerTurn]) -> Int? {
    var shared: [Int: (length: TimeInterval, likeness: Double)] = [:]
    var first = 0
    for turn in speech {
      while first < turns.count, turns[first].end <= turn.start { first += 1 }
      for other in turns[first...] {
        if other.start >= turn.end { break }
        let length = min(turn.end, other.end) - max(turn.start, other.start)
        guard length > 0 else { continue }
        let both = max(turn.end, other.end) - min(turn.start, other.start)
        let voice = voices(of: other.voice)[0]
        shared[voice, default: (0, 0)].length += length
        shared[voice, default: (0, 0)].likeness += length * length / both
      }
    }
    // To the millisecond, for two that are equal not to differ by how they were added up.
    return shared.max {
      (($0.value.length * 1000).rounded(), $0.value.likeness, $1.key)
        < (($1.value.length * 1000).rounded(), $1.value.likeness, $0.key)
    }?.key
  }
}

/// One person heard in a Recording, as a line of its Transcript names them.
public struct Speaker: Hashable, Sendable {
  /// What the Labelling knows them by. Of a merged Speaker it is the voice whose number they have,
  /// and `Labelling.voices(of:)` returns all.
  public let voice: Int

  /// Their place in the order in which they first have a line, from 1, before any Merge. A merged
  /// Speaker has the lowest of theirs, so that everyone else keeps their own.
  public let number: Int

  /// What the person calls them, or `nil` if they go by their number.
  public let name: String?

  /// What they are called without a name, in Hebrew, for a line to read from right to left
  /// wherever it is pasted. It tells apart two who have the same name.
  public var numberLabel: String { "דובר \(number)" }

  /// What they are called in the text.
  public var label: String { name ?? numberLabel }

  /// Name the Speaker `number`, who is `voice` in the Labelling, and has a `name` if the person
  /// gave them one.
  public init(voice: Int, number: Int, name: String? = nil) {
    self.voice = voice
    self.number = number
    self.name = name
  }
}
