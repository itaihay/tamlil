import SwiftUI
import TamlilCore

/// Show Tags in one scrolling row, where a tap picks one or drops it again, and
/// touching and holding one offers to change it everywhere.
struct TagBar: View {
  let tags: [Tag]
  @Binding var picked: Set<Tag.ID>

  /// Called when the person asks to change a Tag or its words, or to remove it.
  let ask: (LibraryRequest) -> Void

  var body: some View {
    ScrollViewReader { row in
      ScrollView(.horizontal) {
        HStack(spacing: Theme.Distance.chipGap) {
          ForEach(tags) { tag in
            chip(for: tag)
          }
        }
        .padding(.horizontal, Theme.Distance.pageMargin)
        .padding(.vertical, Theme.Distance.close)
      }
      .scrollIndicators(.hidden)
      .onChange(of: picked) { old, new in
        // A picked one is wider, and the mark to drop it would be past the edge.
        guard let tag = new.subtracting(old).first else { return }
        withSystemAnimation { row.scrollTo(tag, anchor: .center) }
      }
    }
  }

  /// Show `tag` as a menu that opens only when held. A button with a context menu
  /// would take holding a picked Tag for a tap.
  private func chip(for tag: Tag) -> some View {
    let isPicked = picked.contains(tag.id)
    return Menu {
      Button("Rename", systemImage: "pencil") { ask(.renameTag(tag)) }
      Button("Edit Words", systemImage: "text.badge.plus") { ask(.editWords(tag)) }
      Button("Remove", systemImage: "trash", role: .destructive) { ask(.removeTag(tag)) }
    } label: {
      HStack(spacing: Theme.Distance.chipMark) {
        Text(tag.name)
          .lineLimit(1)
        if isPicked {
          Image(systemName: "xmark")
            .imageScale(.small)
            .accessibilityHidden(true)
        }
      }
      .font(Theme.Style.chip)
      .padding(.horizontal, Theme.Distance.chipInset)
      .padding(.vertical, Theme.Distance.chipPadding)
      .frame(minHeight: Theme.Distance.chipHeight)
      .foregroundStyle(isPicked ? Theme.onBlue : Theme.ink)
      .background(isPicked ? Theme.blueFill : Theme.fill, in: .capsule)
      .contentShape(.capsule)
    } primaryAction: {
      withSystemAnimation {
        if isPicked { picked.remove(tag.id) } else { picked.insert(tag.id) }
      }
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .accessibilityAddTraits(isPicked ? .isSelected : [])
  }
}

/// Show the Tags of a Recording on one line, cut short if they do not fit, or on as many as
/// they take.
struct TagLine: View {
  let tags: [Tag]
  var wraps = false

  var body: some View {
    // Not a `Label`, whose symbol a list sets apart from the text.
    HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.besideIcon) {
      Image(systemName: "tag")
      // Each is isolated from the next, or Hebrew and English ones side by side
      // would be mixed up.
      Text(tags.map { isolated($0.name) }.joined(separator: ", "))
        .lineLimit(wraps ? nil : 1)
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.leading)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Tags: " + tags.map(\.name).joined(separator: ", "))
  }
}
