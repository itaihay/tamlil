import SwiftUI
import TamlilCore
import TamlilEngine

/// Let the person put Tags on one Entry or several, or take them off, by picking
/// one they already use or typing a name. Each tap takes effect at once.
struct TagsSheet: View {
  let library: Library<SpeechModel>
  let entries: Set<Entry.ID>

  /// Called when the person is done.
  let close: () -> Void

  @State private var typed = ""

  /// Whether the last change could not be written for every Entry.
  @State private var hasFailed = false

  private let failureText =
    "Not every recording was changed. Check that there is enough free space."

  @FocusState private var isTyping: Bool

  var body: some View {
    let newTag = library.newTag(named: typed)
    let tags = library.tags(matching: typed)

    NavigationStack {
      List {
        Section {
          HStack(spacing: Theme.Distance.besideText) {
            Image(systemName: "plus")
              .foregroundStyle(Theme.ink2)
              .accessibilityHidden(true)
            TextField(
              "New Tag", text: $typed,
              prompt: Text("New Tag").foregroundStyle(Theme.ink2)
            )
            .foregroundStyle(Theme.ink)
            .focused($isTyping)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit(putTyped)
          }
          if let newTag {
            Button("Create \(quoted(newTag.name))", systemImage: "plus", action: putTyped)
          }
        } footer: {
          if hasFailed {
            Text(failureText)
              .foregroundStyle(Theme.warning)
          } else if tags.isEmpty, newTag == nil {
            Text("Type a name to make your first tag.")
              .foregroundStyle(Theme.ink2)
          } else if !tags.isEmpty, let marks = tagMarksText(entries.count) {
            // Above the marks and not below, where a long list would hide it.
            Text(marks)
              .foregroundStyle(Theme.ink2)
          }
        }
        .sheetCells()
        if !tags.isEmpty {
          Section {
            ForEach(tags) { row(for: $0) }
          }
          .sheetCells()
        }
      }
      // Less than the system's, for half a screen to show the first of the Tags.
      .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
      .sheetBackground()
      .noticesAtTop(isOnRaised: true)
      .navigationTitle(tagsText(entries.count))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
      }
    }
    .presentationDetents([.medium, .large])
  }

  /// Show `tag` with a mark that says whether all of the Entries have it or only
  /// some. A tap puts it on the rest, or takes it off all of them.
  private func row(for tag: Tag) -> some View {
    let spread = library.spread(of: tag.id, over: entries)
    return Button {
      change {
        if spread == .all {
          try library.takeTag(tag.id, off: entries)
        } else {
          try library.putTag(named: tag.name, on: entries)
        }
      }
    } label: {
      HStack {
        Text(tag.name)
          .foregroundStyle(Theme.ink)
        Spacer()
        if spread != .none {
          Image(systemName: spread == .all ? "checkmark" : "minus")
            .foregroundStyle(Theme.blue)
        }
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(tag.name)
    .accessibilityValue(spread == .some ? "On some of the recordings" : "")
    .accessibilityAddTraits(spread == .all ? [.isButton, .isSelected] : .isButton)
  }

  /// Put on the Tag whose name is typed, whether or not there is one yet, and
  /// make way for the next.
  private func putTyped() {
    change {
      try library.putTag(named: typed, on: entries)
      // Submitting takes the keyboard away.
      isTyping = true
    }
  }

  /// Make a `change` to the Tags of the Entries, and clear what is typed unless it
  /// may have to be tried again.
  private func change(_ change: () throws -> Void) {
    do {
      try withSystemAnimation {
        try change()
        typed = ""
        hasFailed = false
      }
    } catch TagFailure.blankName {
      // Nothing was typed, and so nothing is made.
    } catch {
      withSystemAnimation { hasFailed = true }
      AccessibilityNotification.Announcement(failureText).post()
    }
  }
}
