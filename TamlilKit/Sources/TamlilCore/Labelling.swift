import Foundation

/// Hold what one Speaker Detection found in a Recording, for one Transcript of it.
///
/// It is kept beside the Transcript and never changes it (ADR 0005). What was detected is kept as
/// it was heard, and which line is whose is worked out when the Transcript is shown. What the
/// person says of the Speakers since is kept apart from that, so that it can be taken back.
public struct Labelling: Equatable, Sendable {
  /// The models that heard it. A Transcript has at most one Labelling for each pair.
  public let models: SpeakerModels

  /// Who talks when, in seconds from the start of the Recording, in the order they start.
  public let turns: [SpeakerTurn]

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
  /// person made of them since.
  public init(
    models: SpeakerModels, turns: [SpeakerTurn], names: [Int: String] = [:], merges: [Merge] = []
  ) {
    self.models = models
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
    }
  }

  /// Return what the person calls the Speaker who is `voice`, or is merged with it, or `nil` if
  /// they go by their number.
  public func name(of voice: Int) -> String? {
    guard let index = mergeIndex(of: voice) else { return names[voice] }
    let merge = merges[index]
    return merge.voices.lazy.compactMap { merge.names[$0] ?? names[$0] }.first { !$0.isEmpty }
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
  public var separated: Labelling { Labelling(models: models, turns: turns, names: names) }

  private func mergeIndex(of voice: Int) -> Int? {
    merges.firstIndex { $0.voices.contains(voice) }
  }

  /// Whether the same was heard as in `other`, so that a voice is the same Speaker in both.
  public func isSameDetection(as other: Labelling) -> Bool {
    models == other.models && turns == other.turns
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
