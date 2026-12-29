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
    }
    item.tag = renamed
    itemsByID[renamed.id] = item
  }

  /// Add those of `tags` that are missing, and return whether there were any.
  mutating func adopt(_ tags: [Tag]) -> Bool {
    let missing = tags.filter { itemsByID[$0.id] == nil }
    for tag in missing where itemsByID[tag.id] == nil { itemsByID[tag.id] = Item(tag: tag) }
    return !missing.isEmpty
  }
}
