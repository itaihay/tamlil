import AppIntents
import Foundation
import TamlilCore

/// Offer Shortcuts the Tags of the Library to choose from.
///
/// A shortcut keeps `id`, by which it finds the Tag again under whatever name it has by then.
struct TagEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tag"
  static let defaultQuery = TagQuery()

  let id: UUID
  let name: String

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

/// Look for Tags where the app keeps them.
struct TagQuery: EntityStringQuery {
  @MainActor
  func entities(for identifiers: [UUID]) -> [TagEntity] {
    identifiers.compactMap { id in
      SharedLibrary.library.tag(withLastingID: id).map { TagEntity(id: id, name: $0.name) }
    }
  }

  @MainActor
  func entities(matching string: String) -> [TagEntity] {
    SharedLibrary.library.tags(matching: string).compactMap { TagEntity($0) }
  }

  @MainActor
  func suggestedEntities() -> [TagEntity] {
    SharedLibrary.library.tags.compactMap { TagEntity($0) }
  }
}

extension TagEntity {
  @MainActor
  fileprivate init?(_ tag: Tag) {
    guard let id = SharedLibrary.library.lastingID(of: tag.id) else { return nil }
    self.init(id: id, name: tag.name)
  }
}
