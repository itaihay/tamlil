import SwiftUI
import TamlilCore

/// Show one Folder in the list: its name, how many Entries it holds, and in words
/// whether any of them is running, waiting or needs attention.
struct FolderRow: View {
  let folder: Folder

  /// Whether the row has a wash behind it, on which the usual ink is too faint.
  let isOnWash: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        // Beside the count, the name would be broken for want of width.
        VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
          FolderLabel(name: folder.name)
          count
          standing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: Theme.Distance.besideText) {
            FolderLabel(name: folder.name)
            Spacer(minLength: 0)
            standing
            count
          }
          // For a long name or much to say.
          HStack(spacing: Theme.Distance.besideText) {
            VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
              FolderLabel(name: folder.name)
              standing
            }
            Spacer(minLength: 0)
            count
          }
        }
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// What there is to say about the Entries inside, each part a text of its own.
  private var standing: some View {
    Group {
      if let text = folder.runningText {
        Text(text).foregroundStyle(Theme.violet)
      }
      if let text = folder.waitingText {
        Text(text).foregroundStyle(quiet)
      }
      if let text = folder.attentionText {
        Text(text).foregroundStyle(Theme.warning)
      }
    }
    .font(Theme.Style.state)
  }

  private var count: some View {
    Text(folder.countText)
      .foregroundStyle(quiet)
      .accessibilityLabel(folder.spokenCountText)
  }

  private var quiet: Color { isOnWash ? Theme.inkOnWash : Theme.ink2 }
}
