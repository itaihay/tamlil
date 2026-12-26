/// Write out how many things are selected, as the title of the list.
public func selectionText(_ count: Int) -> String { "\(count) Selected" }

/// Write out what is being moved, as the title of choosing where to. Things of both
/// kinds are only counted, because a title has little room.
public func moveText(entries: Int, folders: Int) -> String {
  entries > 0 && folders > 0
    ? "Move \(entries + folders) Items" : "Move \(contentText(entries: entries, folders: folders))"
}

/// Write out whose Tags are being changed, as the title of doing so.
public func tagsText(_ entryCount: Int) -> String {
  entryCount == 1 ? "Tags" : "Tags for \(contentText(entries: entryCount, folders: 0))"
}

/// Say what the marks beside the Tags of `entryCount` Entries mean, or return `nil` for
/// a single one, which either has a Tag or not.
public func tagMarksText(_ entryCount: Int) -> String? {
  switch entryCount {
  case ...1: nil
  case 2: "A check means both recordings have the tag, and a dash that one does."
  default:
    "A check means all \(entryCount) recordings have the tag, and a dash that some do."
  }
}

/// Write out how many Entries and Folders there are as a title does: "2 Recordings and
/// 1 Folder".
func contentText(entries: Int, folders: Int) -> String {
  var parts: [String] = []
  if entries > 0 { parts.append(entries == 1 ? "1 Recording" : "\(entries) Recordings") }
  if folders > 0 { parts.append(folders == 1 ? "1 Folder" : "\(folders) Folders") }
  return parts.joined(separator: " and ")
}
