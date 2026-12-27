import Foundation

/// Hold the names of the Library's Folders and which is in which, and the rules
/// that both follow.
///
/// It knows nothing of Entries or of the disk. A change that is refused leaves
/// it as it was.
struct FolderTree: Sendable {
  /// What is kept of one Folder. It is written to disk as it is, so a change to
  /// these fields has to raise `SavedFolders.currentFormat`.
  struct Node: Codable, Sendable {
    let id: UUID
    var name: String

    /// The Folder it is in. One that does not exist stands for the main page,
    /// as `nil` does.
    var parent: UUID?
  }

  private var nodesByID: [UUID: Node]

  /// Every Folder, in no particular order.
  var nodes: [Node] { Array(nodesByID.values) }

  /// Hold no Folders.
  init() { nodesByID = [:] }

  /// Hold `nodes`, or return `nil` if they cannot be a tree because an id is
  /// repeated or a Folder is inside itself.
  init?(nodes: [Node]) {
    nodesByID = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    guard nodesByID.count == nodes.count else { return nil }
    for node in nodes {
      var seen: Set<UUID> = []
      var next: Node? = node
      while let current = next {
        guard seen.insert(current.id).inserted else { return nil }
        next = current.parent.flatMap { nodesByID[$0] }
      }
    }
  }

  /// Return `place` if there is such a Folder, and otherwise the main page.
  func existing(_ place: UUID?) -> UUID? {
    place.flatMap { nodesByID[$0] }?.id
  }

  /// Return the Folder `id`, or `nil` if there is none.
  func folder(_ id: UUID) -> Node? { nodesByID[id] }

  /// Return the Folders directly in `place`, by name.
  func folders(in place: UUID?) -> [Node] {
    let place = existing(place)
    return nodesByID.values.filter { existing($0.parent) == place }.sorted {
      let order = $0.name.localizedStandardCompare($1.name)
      // Names that sort alike keep one order all the same.
      return order == .orderedSame
        ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
    }
  }

  /// Return the Folders to open one after another, from the main page, to get to
  /// `place`, which is the last of them.
  func path(to place: UUID?) -> [UUID] {
    var path: [UUID] = []
    var next = existing(place)
    while let current = next {
      path.append(current)
      next = existing(nodesByID[current]?.parent)
    }
    return path.reversed()
  }

  /// Add a Folder named `name` in `place`, and return its id.
  mutating func make(named name: String, in place: UUID?) throws(FolderFailure) -> UUID {
    let node = Node(id: UUID(), name: try Self.cleaned(name), parent: existing(place))
    try checkNames(of: [node], in: node.parent)
    nodesByID[node.id] = node
    return node.id
  }

  /// Give the Folder `id`, if there is one, the name `name`.
  mutating func rename(_ id: UUID, to name: String) throws(FolderFailure) {
    guard var node = nodesByID[id] else { return }
    node.name = try Self.cleaned(name)
    try checkNames(of: [node], in: node.parent)
    nodesByID[id] = node
  }

  /// Put those of the Folders `ids` that exist in `place`, with all that is in
  /// them.
  mutating func move(_ ids: Set<UUID>, to place: UUID?) throws(FolderFailure) {
    guard ids.isDisjoint(with: path(to: place)) else { throw .insideItself }
    let place = existing(place)
    let moved = ids.compactMap { nodesByID[$0] }
    try checkNames(of: moved, in: place)
    for node in moved { nodesByID[node.id]?.parent = place }
  }

  /// Return the place nearest around the Folder `id` that is left once those of `ids`
  /// are gone.
  func place(above id: UUID, without ids: Set<UUID>) -> UUID? {
    path(to: id).dropLast().last { !ids.contains($0) }
  }

  /// Take out the Folders `ids`, and move those directly in them up to the first place
  /// that is left.
  mutating func removeKeepingInner(_ ids: Set<UUID>) throws(FolderFailure) {
    var inner: [UUID?: [Node]] = [:]
    for id in ids {
      inner[place(above: id, without: ids), default: []] += folders(in: id).filter {
        !ids.contains($0.id)
      }
    }
    // They go first, so that an inner Folder may well have the name of one of them.
    var changed = self
    for id in ids { changed.nodesByID[id] = nil }
    // All of them before any is checked, since one whose Folder is gone would count as
    // being on the main page.
    for (place, nodes) in inner {
      for node in nodes { changed.nodesByID[node.id]?.parent = place }
    }
    for (place, nodes) in inner { try changed.checkNames(of: nodes, in: place) }
    self = changed
  }

  /// Take out the Folder `id` and every Folder inside it.
  mutating func removeWithInner(_ id: UUID) {
    for inner in folders(in: id) { removeWithInner(inner.id) }
    nodesByID[id] = nil
  }

  /// Return `name` without the spaces and line breaks around it.
  private static func cleaned(_ name: String) throws(FolderFailure) -> String {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw .blankName }
    return name
  }

  /// Make sure that `arrivals` can be in `place` without two Folders there
  /// having the same name. Where one of them is now does not matter.
  private func checkNames(of arrivals: [Node], in place: UUID?) throws(FolderFailure) {
    let ids = Set(arrivals.map(\.id))
    var present = folders(in: place).filter { !ids.contains($0.id) }
    var taken: [String] = []
    for arrival in arrivals {
      if let other = present.first(where: { Self.isSame($0.name, arrival.name) }),
        !taken.contains(other.name)
      {
        taken.append(other.name)
      }
      present.append(arrival)
    }
    guard taken.isEmpty else {
      throw .namesTaken(taken.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }
  }

  private static func isSame(_ one: String, _ other: String) -> Bool {
    one.compare(other, options: .caseInsensitive) == .orderedSame
  }
}
