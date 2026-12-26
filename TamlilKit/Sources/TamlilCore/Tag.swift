import Foundation

/// Hold one Tag of the Library, as the screens present it.
///
/// Tags are in alphabetical order, by the same rule as Folders.
public struct Tag: Identifiable, Hashable, Comparable, Sendable {
  /// What makes it the same Tag as another: the name, whatever its case.
  public struct ID: Hashable, Sendable {
    fileprivate let folded: String
  }

  public let id: ID

  /// What the person calls it, in the one spelling it has on every Entry.
  public let name: String

  fileprivate init(spelled name: String) {
    self.name = name
    id = ID(folded: name.folding(options: .caseInsensitive, locale: nil))
  }

  /// Make the Tag that the person means by what they `typed`, without the spaces
  /// and line breaks around it, or return `nil` if that leaves nothing.
  init?(typed: String) {
    let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return nil }
    self.init(spelled: name)
  }

  public static func < (one: Tag, other: Tag) -> Bool {
    let order = one.name.localizedStandardCompare(other.name)
    // Names that sort alike keep one order all the same.
    return order == .orderedSame ? one.name < other.name : order == .orderedAscending
  }
}

/// A Tag is written to disk as its name alone.
extension Tag: Codable {
  public init(from decoder: any Decoder) throws {
    self.init(spelled: try decoder.singleValueContainer().decode(String.self))
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(name)
  }
}

/// How many of several Entries have a Tag.
public enum TagSpread: Equatable, Sendable {
  case none, some, all
}

/// Why something could not be done to a Tag.
public enum TagFailure: Error, Equatable, Sendable {
  /// The name has nothing in it but spaces and line breaks.
  case blankName

  /// Renaming would make it one with this Tag, which the person has to agree to
  /// first.
  case nameTaken(Tag)

  /// Not every Entry could be written to disk. Those that were stay changed, and
  /// doing the same again finishes it.
  case notWritten
}
