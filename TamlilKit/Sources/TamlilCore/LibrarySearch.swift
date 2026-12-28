import Foundation

/// Hold what a search of the Library has found.
public struct SearchResults: Equatable, Sendable {
  /// The words that were searched for.
  public let words: SearchWords

  /// Every Entry in whose name, Transcript or Summary the words occur, the most
  /// recently added first.
  public let entries: [FoundEntry]

  /// How many Matches there are in all their Transcripts, and in the Summaries of those
  /// found only by that, in words, or `nil` if every Entry was found by its name alone.
  public var matchCountText: String? {
    let count = entries.reduce(0) { $0 + ($1.spoken?.count ?? $1.written?.count ?? 0) }
    return count > 0 ? matchesText(count) : nil
  }

  /// What VoiceOver says of it all, since the list changes away from where it is.
  public var spokenText: String {
    guard !entries.isEmpty else { return nothingFoundText }
    return [recordingCountText(entries.count), matchCountText].compactMap(\.self)
      .joined(separator: ", ")
  }

  /// What is said in place of the list if there is nothing in it.
  public var nothingFoundText: String { "Nothing found for \(quoted(words.typed))" }
}

/// Write out how many Matches there are, in words.
private func matchesText(_ count: Int) -> String {
  count == 1 ? "1 match" : "\(count) matches"
}

/// Name what a search looks through.
public enum SearchScope: Sendable {
  /// Every Entry.
  case library
  /// The Entries in the Folder that is open, at any depth.
  case folder
  /// The Entries that have every picked Tag.
  case pickedTags

  /// What a person can try once nothing was found, and how to look further if only a
  /// part of the Library was searched.
  public var nothingFoundAdvice: String {
    let advice = "Check the spelling, or try fewer words."
    return switch self {
    case .library:
      advice
    case .folder:
      advice + " Only this folder was searched. To search everything, go back to the Library."
    case .pickedTags:
      advice + " Only recordings with the picked tags were searched. To search the others too, "
        + "tap a picked tag to drop it."
    }
  }
}

/// Hold one Entry that a search of the Library has found, and why.
public struct FoundEntry: Identifiable, Equatable, Sendable {
  public let entry: Entry

  /// Where the words occur in its name, which may be nowhere.
  public let nameRanges: [Range<String.Index>]

  /// What was found in its Transcript, or `nil` if the words were not spoken or
  /// there is no Transcript to search.
  public let spoken: SpokenMatches?

  /// What was found in its Summary, or `nil` if there was nothing. It is `nil` too if the
  /// words are in its name or were spoken, since the Entry is then found without it.
  public let written: WrittenMatches?

  /// The Folder it is in, or `nil` on the main page.
  let folder: Folder.ID?

  /// The name of the Folder it is in, if what was found is in more than one
  /// place. It stays `nil` for an Entry on the main page.
  public internal(set) var folderName: String?

  public var id: Entry.ID { entry.id }
}

/// Sum up the Matches in one Transcript, of which there is at least one.
public struct SpokenMatches: Equatable, Sendable {
  public let count: Int

  /// How many there are, in words.
  public var countText: String { matchesText(count) }

  /// The Segment in which the first Match begins.
  public let firstSegment: Segment

  /// The part of that Segment's text which the first Match covers.
  public let range: Range<String.Index>
}

/// Sum up the Matches in one Summary, of which there is at least one. None runs from one
/// line into the next, since each line is a text of its own.
public struct WrittenMatches: Equatable, Sendable {
  public let count: Int

  /// How many there are, in words.
  public var countText: String { matchesText(count) }

  /// The text of the line in which the first Match is.
  public let firstLine: String

  /// The part of that line which the first Match covers.
  public let range: Range<String.Index>
}

/// Hold what one search found out about one Entry, which may be nothing.
struct Finding: Sendable {
  /// The name that was searched, which the Entry may have lost since.
  let name: String
  let nameRanges: [Range<String.Index>]
  let spoken: SpokenMatches?
  let written: WrittenMatches?
}

/// Search the names, the Transcripts and the Summaries of Entries, away from the main actor,
/// holding on to each text once it has been read.
///
/// One of these serves a search from its first letter to its end, and is then
/// let go with everything it holds.
actor EntrySearcher {
  /// A Transcript that was read, in both of its forms.
  private struct Prepared {
    let transcript: Transcript
    let searchable: SearchableTranscript
  }

  private let files: RecordingFiles<EntryDetails>

  /// The model whose Transcript is searched in an Entry that does not say which it shows.
  private let model: ModelID

  /// What came of reading each Transcript so far, where `nil` stands for one that cannot be read,
  /// with the model and the revision it was read for.
  private var prepared: [Entry.ID: (model: ModelID, revision: Int, text: Prepared?)] = [:]

  /// The lines of each Summary read so far, with the revision they were read for.
  private var summaries: [Entry.ID: (revision: Int, lines: [String])] = [:]

  init(files: RecordingFiles<EntryDetails>, model: ModelID) {
    self.files = files
    self.model = model
  }

  /// Look for `words` in the names of all `entries`, in the Transcripts of the finished
  /// ones and, where they were not spoken, in the Summaries. Return `nil` if the task was
  /// cancelled.
  ///
  /// `revisions` gives an Entry another number each time its Transcript or its Summary has
  /// changed, which is then read again.
  func find(
    _ words: SearchWords, in entries: [Entry], revisions: [Entry.ID: TextRevisions]
  ) -> [Entry.ID: Finding]? {
    var findings: [Entry.ID: Finding] = [:]
    for entry in entries {
      if Task.isCancelled { return nil }
      let revision = revisions[entry.id] ?? TextRevisions()
      let spoken =
        entry.state == .finished
        ? spokenMatches(of: words, in: entry, revision: revision.transcript) : nil
      let written =
        spoken == nil && entry.hasSummary
        ? writtenMatches(of: words, in: entry.id, revision: revision.summary) : nil
      findings[entry.id] = Finding(
        name: entry.name, nameRanges: words.ranges(in: entry.name), spoken: spoken,
        written: written)
    }
    return findings
  }

  private func spokenMatches(
    of words: SearchWords, in entry: Entry, revision: Int
  ) -> SpokenMatches? {
    guard let prepared = prepare(entry, revision: revision) else { return nil }
    let matches = prepared.searchable.matches(of: words)
    guard let first = matches.first?.parts.first else { return nil }
    return SpokenMatches(
      count: matches.count, firstSegment: prepared.transcript.segments[first.segment],
      range: first.range)
  }

  private func writtenMatches(
    of words: SearchWords, in id: Entry.ID, revision: Int
  ) -> WrittenMatches? {
    let found = summaryLines(of: id, revision: revision)
      .map { (line: $0, ranges: words.ranges(in: $0)) }
      .filter { !$0.ranges.isEmpty }
    guard let first = found.first else { return nil }
    return WrittenMatches(
      count: found.reduce(0) { $0 + $1.ranges.count }, firstLine: first.line,
      range: first.ranges[0])
  }

  /// Return the lines of the Summary of the Entry `id`, reading each `revision` only once.
  private func summaryLines(of id: Entry.ID, revision: Int) -> [String] {
    if let known = summaries[id], known.revision == revision { return known.lines }
    let lines = files.summary(of: id)?.elements.map(\.text) ?? []
    summaries[id] = (revision, lines)
    return lines
  }

  /// Return the Transcript that `entry` shows, reading each `revision` only once.
  private func prepare(_ entry: Entry, revision: Int) -> Prepared? {
    let model = entry.shownModel ?? model
    if let known = prepared[entry.id], known.model == model, known.revision == revision {
      return known.text
    }
    let result = files.transcript(of: entry.id, preferring: model).map {
      Prepared(transcript: $0, searchable: SearchableTranscript($0))
    }
    prepared[entry.id] = (model, revision, result)
    return result
  }
}
