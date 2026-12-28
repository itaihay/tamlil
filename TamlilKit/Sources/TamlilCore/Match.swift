import Foundation

/// Hold one place in a Transcript where the words searched for were spoken.
public struct Match: Equatable, Sendable {
  /// The part of a Match that lies in one Segment.
  public struct Part: Equatable, Sendable {
    /// The place of the Segment in its Transcript, or of the line if lines were searched.
    public let segment: Int

    /// What the Match covers of the Segment's text, always in whole characters.
    public let range: Range<String.Index>
  }

  /// What it covers of each Segment it touches, in the order spoken. There is
  /// always at least one part.
  public let parts: [Part]
}

/// Hold the words a person searches for, ready to be compared.
///
/// Everything that is searched follows the same rules. Vowel points and
/// punctuation count for nothing, a hyphen or a maqaf is a space, and so is any
/// run of spaces or the break between two Segments. A final letter is the same
/// as its ordinary form, and an upper case letter the same as its lower case
/// one. What is left is found wherever it occurs, also inside a word.
public struct SearchWords: Equatable, Sendable {
  /// The words as they were typed, without any space around them.
  public let typed: String

  fileprivate let letters: ArraySlice<Unicode.Scalar>

  /// Prepare what was `typed`, or return `nil` if it holds nothing that can be
  /// searched for.
  public init?(_ typed: String) {
    self.typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    var letters = ComparableText([typed]).letters[...]
    // Never more than one at either end.
    if letters.first == ComparableText.space { letters.removeFirst() }
    if letters.last == ComparableText.space { letters.removeLast() }
    guard !letters.isEmpty else { return nil }
    self.letters = letters
  }

  /// Return every part of `name` in which these words occur, in order and
  /// without overlapping.
  public func ranges(in name: String) -> [Range<String.Index>] {
    ComparableText([name]).matches(of: letters).flatMap { $0.parts.map(\.range) }
  }
}

/// Hold a Transcript in the form that is searched, which takes longer to make
/// than to search.
public struct SearchableTranscript: Sendable {
  private let text: ComparableText

  /// Prepare `transcript` for any number of searches.
  public init(_ transcript: Transcript) {
    text = ComparableText(transcript.segments.map(\.text))
  }

  /// Prepare the `lines` of a Transcript, as they are shown, for any number of searches.
  public init(_ lines: [SpokenLine]) {
    text = ComparableText(lines.map(\.text))
  }

  /// Return every Match of `words`, in the order spoken and without
  /// overlapping, counted from the start.
  ///
  /// Only what was spoken is searched, and so neither timestamps nor Speakers.
  public func matches(of words: SearchWords) -> [Match] {
    text.matches(of: words.letters)
  }
}

/// Hold pieces of text as the one run of letters and single spaces that is
/// compared, along with where each of them came from.
private struct ComparableText: Sendable {
  /// Where one letter came from: the character that starts so many UTF-8 bytes
  /// into a piece. Small, because an hour of speech has some 60,000 of them.
  private struct Origin: Equatable {
    let piece: Int32
    let offset: Int32
  }

  static let space: Unicode.Scalar = " "

  private let pieces: [String]
  private(set) var letters: [Unicode.Scalar] = []

  /// The origin of each of the `letters`.
  private var origins: [Origin] = []

  init(_ pieces: [String]) {
    self.pieces = pieces
    for (index, piece) in pieces.enumerated() {
      var origin = Origin(piece: Int32(index), offset: 0)
      append(Self.space, from: origin)
      for character in piece {
        for scalar in Self.simplified(character) { append(scalar, from: origin) }
        origin = Origin(
          piece: origin.piece, offset: origin.offset + Int32(character.utf8.count))
      }
    }
  }

  /// Find `words`, which neither start nor end with a space.
  func matches(of words: ArraySlice<Unicode.Scalar>) -> [Match] {
    guard let first = words.first else { return [] }
    var matches: [Match] = []
    var start = 0
    while start + words.count <= letters.count {
      let end = start + words.count
      guard letters[start] == first, letters[start..<end] == words else {
        start += 1
        continue
      }
      matches.append(match(covering: start..<end))
      start = end
      // One character can stand for several letters, and is covered whole.
      while start < letters.count, origins[start] == origins[end - 1] { start += 1 }
    }
    return matches
  }

  /// Say which parts of the original text the letters in `range` came from.
  private func match(covering range: Range<Int>) -> Match {
    var parts: [Match.Part] = []
    var rest = range.filter { letters[$0] != Self.space }[...]
    while let first = rest.first {
      let piece = origins[first].piece
      let inPiece = rest.prefix { origins[$0].piece == piece }
      rest = rest.dropFirst(inPiece.count)
      let text = pieces[Int(piece)]
      let lower = text.utf8.index(text.startIndex, offsetBy: Int(origins[first].offset))
      let last = text.utf8.index(
        text.startIndex, offsetBy: Int(origins[inPiece.last ?? first].offset))
      parts.append(Match.Part(segment: Int(piece), range: lower..<text.index(after: last)))
    }
    return Match(parts: parts)
  }

  /// Take in one scalar of the original text, in the form that is compared.
  private mutating func append(_ scalar: Unicode.Scalar, from origin: Origin) {
    guard let letter = Self.comparable(scalar) else { return }
    if letter == Self.space, letters.last == Self.space { return }
    letters.append(letter)
    origins.append(origin)
  }

  /// Return the scalars of `character` in lower case, with any points and
  /// accents apart from their letter.
  private static func simplified(_ character: Character) -> String.UnicodeScalarView {
    let scalars = character.unicodeScalars
    // Nearly every character is Hebrew or ASCII, where only the case can
    // matter, and taking the long way for each would be far slower.
    if scalars.allSatisfy({ ("\u{0591}"..."\u{05F4}").contains($0) }) {
      return scalars
    }
    if character.isASCII { return character.lowercased().unicodeScalars }
    return character.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars
  }

  /// Return what `scalar` is compared as, or `nil` if it counts for nothing.
  private static func comparable(_ scalar: Unicode.Scalar) -> Unicode.Scalar? {
    switch scalar {
    case "ך": return "כ"
    case "ם": return "מ"
    case "ן": return "נ"
    case "ף": return "פ"
    case "ץ": return "צ"
    case "א"..."ת", "a"..."z": return scalar
    default: break
    }
    if scalar.properties.isWhitespace { return space }
    switch scalar.properties.generalCategory {
    case .dashPunctuation:
      return space
    case .nonspacingMark, .format, .connectorPunctuation, .openPunctuation, .closePunctuation,
      .initialPunctuation, .finalPunctuation, .otherPunctuation:
      return nil
    default:
      return scalar
    }
  }
}
