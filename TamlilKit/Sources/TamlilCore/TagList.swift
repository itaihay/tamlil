import Foundation

/// Hold the Tags there are, whether or not any Recording has them, each with its words.
///
/// It knows nothing of Recordings or of the disk.
struct TagList: Sendable {
  /// What is kept of one Tag. It is written to disk as it is, so a change to these fields has to
  /// raise `SavedTags.currentFormat`.
  struct Item: Codable, Sendable {
    /// What a shortcut knows it by, which stays the same when it is renamed.
    var lastingID = UUID()

    /// What shortcuts know the Tags by that were joined with it.
    var joinedIDs: [UUID] = []

    var tag: Tag

    /// The words that help the Transcription of the Recordings that have it, as they were typed.
    var words: [String] = []

    /// How those in English letters are written in Hebrew ones, by the line they belong to. It is
    /// `nil` in a list from before there were any.
    ///
    /// A line that is missing has yet to be written so. One with none has no usable spelling, or
    /// the person removed them, and is not written again.
    var spellings: [String: [String]]?

    /// The lines that have yet to be written in Hebrew letters.
    var unspelled: [String] {
      words.filter { HebrewSpelling.isNeeded(for: $0) && spellings?[$0] == nil }
    }

    /// All that is listened for: each line, followed by its spellings.
    var helpfulWords: [String] {
      TagWords.unique(words.flatMap { [$0] + (spellings?[$0] ?? []) })
    }

    /// Keep `spellings` as those of `line`.
    mutating func add(_ spellings: [String], of line: String) {
      var all = self.spellings ?? [:]
      all[line] = spellings
      self.spellings = all
    }

    /// Take `words` in place of those it has, with what the person `changed` about the spellings of
    /// some lines. The others keep theirs, and those of lines that are gone go too.
    mutating func set(_ words: [String], changing changed: [String: [String]]) {
      self.words = words
      let all = (spellings ?? [:]).merging(changed) { _, new in new }
      spellings = all.filter { words.contains($0.key) }
    }
  }

  private var itemsByID: [Tag.ID: Item] = [:]

  /// Hold no Tags.
  init() {}

  /// Hold `items`. Of two for the same Tag, the first counts.
  init(items: [Item]) {
    itemsByID = Dictionary(items.map { ($0.tag.id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  /// All of them, by name.
  var items: [Item] { itemsByID.values.sorted { $0.tag < $1.tag } }

  subscript(id: Tag.ID) -> Item? {
    get { itemsByID[id] }
    set { itemsByID[id] = newValue }
  }

  /// Return the Tag that is known by `lastingID`, or into which that one was joined.
  func tag(withLastingID lastingID: UUID) -> Tag? {
    itemsByID.values.first { $0.lastingID == lastingID || $0.joinedIDs.contains(lastingID) }?.tag
  }

  /// Give the Tag `id`, if there is one, the name of `renamed`. If there is another Tag of that
  /// name, the two become one, with the words of both.
  mutating func rename(_ id: Tag.ID, to renamed: Tag) {
    guard var item = itemsByID.removeValue(forKey: id) else { return }
    if let other = itemsByID[renamed.id] {
      item.joinedIDs = other.joinedIDs + item.joinedIDs + [item.lastingID]
      item.lastingID = other.lastingID
      item.words = TagWords.unique(other.words + item.words)
      item.spellings = (other.spellings ?? [:]).merging(item.spellings ?? [:]) { first, _ in first }
    }
    item.tag = renamed
    itemsByID[renamed.id] = item
  }

  /// The lines of all Tags that have yet to be written in Hebrew letters, each once.
  var unspelled: [String] { TagWords.unique(items.flatMap(\.unspelled)) }

  /// Give `line` these `spellings` in every Tag that has it and lacks them, and return whether
  /// there was any.
  mutating func spell(_ line: String, as spellings: [String]) -> Bool {
    let lacking = items.filter { $0.unspelled.contains(line) }.map(\.tag.id)
    for id in lacking { itemsByID[id]?.add(spellings, of: line) }
    return !lacking.isEmpty
  }

  /// Add those of `tags` that are missing, and return whether there were any.
  mutating func adopt(_ tags: [Tag]) -> Bool {
    let missing = tags.filter { itemsByID[$0.id] == nil }
    for tag in missing where itemsByID[tag.id] == nil { itemsByID[tag.id] = Item(tag: tag) }
    return !missing.isEmpty
  }
}
