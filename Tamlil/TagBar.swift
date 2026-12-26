import SwiftUI
import TamlilCore

/// Show Tags in one scrolling row, where a tap picks one or drops it again, and
/// touching and holding one offers to change it everywhere.
struct TagBar: View {
  let tags: [Tag]
  @Binding var picked: Set<Tag.ID>

  /// Called when the person asks to rename or remove a Tag.
  let ask: (LibraryRequest) -> Void

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        ForEach(tags) { tag in
          chip(for: tag)
        }
      }
      .padding(.horizontal)
      .padding(.vertical, 8)
    }
    .scrollIndicators(.hidden)
    .background(.bar)
  }

  /// Show `tag` as a menu that opens only when held. A button with a context menu
  /// would take holding a picked Tag for a tap.
  private func chip(for tag: Tag) -> some View {
    let isPicked = picked.contains(tag.id)
    return Menu {
      Button("Rename", systemImage: "pencil") { ask(.renameTag(tag)) }
      Button("Remove", systemImage: "trash", role: .destructive) { ask(.removeTag(tag)) }
    } label: {
      HStack(spacing: 4) {
        Text(tag.name)
          .lineLimit(1)
        if isPicked {
          Image(systemName: "xmark")
            .imageScale(.small)
            .accessibilityHidden(true)
        }
      }
      .font(.subheadline)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .foregroundStyle(isPicked ? Color.white : .primary)
      .background(isPicked ? Color.accentColor : Color(.secondarySystemFill), in: .capsule)
      .contentShape(.capsule)
    } primaryAction: {
      withAnimation {
        if isPicked { picked.remove(tag.id) } else { picked.insert(tag.id) }
      }
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .accessibilityAddTraits(isPicked ? .isSelected : [])
  }
}

/// Show the Tags of an Entry on one line, cut short if they do not fit.
struct TagLine: View {
  let tags: [Tag]

  var body: some View {
    Label {
      // Each is isolated from the next, or Hebrew and English ones side by side
      // would be mixed up.
      Text(tags.map { "\u{2068}\($0.name)\u{2069}" }.joined(separator: ", "))
        .lineLimit(1)
    } icon: {
      Image(systemName: "tag")
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Tags: " + tags.map(\.name).joined(separator: ", "))
  }
}
