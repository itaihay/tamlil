import Foundation

/// One voice that was heard in one Stretch, with what it takes to know it again in the others.
struct HeardVoice {
  /// The place of the Stretch in the Recording.
  let stretch: Int

  /// What it sounds like, as a vector of length 1, or of zeros if that could not be told.
  let embedding: [Float]

  /// How long it talks in that Stretch, in seconds.
  let speech: TimeInterval
}

/// Work out which voices of different Stretches are one Speaker.
///
/// When in doubt it keeps two voices apart, because a Merge can fix that and nothing can separate
/// two people who were taken for one (ADR 0002).
enum VoiceMatching {
  /// How far apart two voices of different Stretches may be, by the angle between their
  /// embeddings, to be one Speaker.
  ///
  /// It is provisional until #44 has tried it on real meetings. On test Recordings made of
  /// scripted voices, with noise and echo in some, 19 in 20 pairs of one person were within 0.32,
  /// and the closest that two people came was 0.41. It is lower than what the engine goes by within
  /// a Stretch, since a mistake here is for the whole Recording.
  static let threshold: Float = 0.4

  /// The most Speakers that are reported. With more, voices are joined that otherwise stay apart.
  static let mostSpeakers = 10

  /// Return which Speaker each of `voices` is, as a number from 0.
  ///
  /// The closest are joined first, and two groups only if each voice of one is within the
  /// `threshold` of each of the other. So a voice between two people joins one of them and does
  /// not bring the two together. Two voices of one Stretch are never joined, since the engine heard
  /// them apart. Speakers are numbered in the order of their first voice.
  static func speakers(of voices: [HeardVoice], threshold: Float = threshold) -> [Int] {
    var groups = voices.indices.map { [$0] }
    var distances = voices.map { voice in
      voices.map { other in
        voice.stretch == other.stretch
          ? .infinity : distance(from: voice.embedding, to: other.embedding)
      }
    }
    /// The group that each is closest to. Joining others only moves them away, so it stays right
    /// until one of the two is joined.
    var closest = voices.indices.map { place(ofLeastIn: distances[$0]) }

    while let one = groups.indices.min(by: {
      distances[$0][closest[$0]] < distances[$1][closest[$1]]
    }), distances[one][closest[one]] <= threshold {
      let other = closest[one]
      groups[one] += groups[other]
      groups[other] = []
      for index in groups.indices {
        let farther = max(distances[one][index], distances[other][index])
        distances[one][index] = farther
        distances[index][one] = farther
        distances[other][index] = .infinity
        distances[index][other] = .infinity
      }
      for index in groups.indices
      where index == one || index == other || closest[index] == one || closest[index] == other {
        closest[index] = place(ofLeastIn: distances[index])
      }
    }

    groups = groups.filter { !$0.isEmpty }
    if groups.count > mostSpeakers {
      groups = joinedByTheirSound(groups, in: voices, threshold: threshold)
      groups = atMost(mostSpeakers, of: groups, in: voices)
    }
    var speakers = voices.map { _ in 0 }
    for (speaker, group) in groups.map({ $0.sorted() }).sorted(by: { $0[0] < $1[0] }).enumerated() {
      for voice in group { speakers[voice] = speaker }
    }
    return speakers
  }

  /// Return the `groups`, which are too many, with those joined that sound within the `threshold`
  /// of each other as a whole, the closest first, until there are few enough.
  ///
  /// In hours of speech somebody has a few Stretches in which they sound unlike themselves, and so
  /// ends up in several groups. As a whole these sound alike, which two people do not. Without
  /// this, what is left over of those who talk the most would take the places of people who say
  /// less, who would then be joined with somebody else. Two groups heard in one Stretch are not
  /// joined.
  private static func joinedByTheirSound(
    _ groups: [[Int]], in voices: [HeardVoice], threshold: Float
  ) -> [[Int]] {
    var groups = groups
    var sounds = groups.map { sound(of: $0, in: voices) }
    var stretches = groups.map { Set($0.map { voices[$0].stretch }) }
    func apart(_ one: Int, _ other: Int) -> Float {
      one == other || !stretches[one].isDisjoint(with: stretches[other])
        ? .infinity : distance(from: sounds[one], to: sounds[other])
    }
    var distances = groups.indices.map { one in groups.indices.map { apart(one, $0) } }

    var count = groups.count
    while count > mostSpeakers {
      let closest = distances.map { place(ofLeastIn: $0) }
      guard
        let one = groups.indices.min(by: {
          distances[$0][closest[$0]] < distances[$1][closest[$1]]
        }), distances[one][closest[one]] <= threshold
      else { break }
      let other = closest[one]
      groups[one] += groups[other]
      groups[other] = []
      stretches[one].formUnion(stretches[other])
      sounds[one] = sound(of: groups[one], in: voices)
      for index in groups.indices {
        let distance = groups[index].isEmpty ? .infinity : apart(one, index)
        distances[one][index] = distance
        distances[index][one] = distance
        distances[other][index] = .infinity
        distances[index][other] = .infinity
      }
      count -= 1
    }
    return groups.filter { !$0.isEmpty }
  }

  /// Return the `groups` that talk the most, at most `count` of them, each with the others that
  /// sound most like it.
  ///
  /// Every line has to be somebody's, so with too many voices some have to be joined in spite of
  /// the doubt. Those who talk the most are never joined with each other, which keeps the mistake
  /// to the few lines of those who say the least. Many of those are no person of their own, but
  /// scraps of a voice that the engine did not recognize.
  private static func atMost(
    _ count: Int, of groups: [[Int]], in voices: [HeardVoice]
  ) -> [[Int]] {
    guard groups.count > count else { return groups }
    let ranked = groups.map { (group: $0, speech: $0.reduce(0) { $0 + voices[$1].speech }) }
      .sorted { ($0.speech, $1.group[0]) > ($1.speech, $0.group[0]) }
      .map(\.group)
    let kept = ranked.prefix(count).map { group in
      (sound: sound(of: group, in: voices), stretches: Set(group.map { voices[$0].stretch }))
    }
    var joined = Array(ranked.prefix(count))
    for group in ranked.dropFirst(count) {
      let sound = sound(of: group, in: voices)
      let stretches = Set(group.map { voices[$0].stretch })
      // Somebody heard beside it in the same Stretch is only taken if all of them were.
      let apart = kept.indices.filter { kept[$0].stretches.isDisjoint(with: stretches) }
      let choices = apart.isEmpty ? Array(kept.indices) : apart
      if let likeliest = choices.min(by: {
        distance(from: sound, to: kept[$0].sound) < distance(from: sound, to: kept[$1].sound)
      }) {
        joined[likeliest] += group
      }
    }
    return joined
  }

  /// Return what the voices of `group` sound like together, as a vector of length 1. The longer
  /// one talks, the more it counts.
  private static func sound(of group: [Int], in voices: [HeardVoice]) -> [Float] {
    var sum = voices[group[0]].embedding.map { _ in Float(0) }
    for voice in group.map({ voices[$0] }) {
      for (index, value) in voice.embedding.enumerated() {
        sum[index] += value * Float(voice.speech)
      }
    }
    let length = sum.reduce(0) { $0 + $1 * $1 }.squareRoot()
    return length > 0 ? sum.map { $0 / length } : sum
  }

  /// Return how far apart two voices are: 0 for the same, and at most 2.
  private static func distance(from one: [Float], to other: [Float]) -> Float {
    1 - zip(one, other).reduce(0) { $0 + $1.0 * $1.1 }
  }

  /// Return the place of the first of the smallest of `values`, or 0 if there are none.
  private static func place(ofLeastIn values: [Float]) -> Int {
    values.indices.min { values[$0] < values[$1] } ?? 0
  }
}
