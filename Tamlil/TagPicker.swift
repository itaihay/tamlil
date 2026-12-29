import SwiftUI
import TamlilCore
import TamlilEngine

/// List the Tags there are for the person to pick from, below a field for the name of another,
/// which can be made with a tap or, by way of a page of its own, with words that help Transcriptions.
///
/// It is a screen of a `NavigationStack`. What picking comes to is up to whoever shows it.
struct TagPicker: View {
  let library: Library<SpeechModel>

  /// Whether what the person is choosing for has a Tag.
  let spread: (Tag.ID) -> TagSpread

  /// What the marks beside the Tags mean, if that has to be said.
  var marks: String?

  /// Called with a Tag whose row was tapped, to put it on or take it off.
  let toggle: (Tag) throws -> Void

  /// Called with a Tag that was typed or made, to put it on.
  let put: (Tag) throws -> Void

  @State private var typed = ""

  /// Whether the last change could not be written.
  @State private var hasFailed = false

  /// The name to make a Tag with on a page of its own, while that is open.
  @State private var advancedName: String?

  private let failureText = "Not everything was saved. Check that there is enough free space."

  @FocusState private var isTyping: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let newTag = library.newTag(named: typed)
    let tags = library.tags(matching: typed)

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
        if let newTag { creation(of: newTag) }
      } footer: {
        if hasFailed {
          Text(failureText)
            .foregroundStyle(Theme.warning)
        } else if tags.isEmpty, newTag == nil {
          Text("Type a name to make your first tag.")
            .foregroundStyle(Theme.ink2)
        } else if newTag != nil {
          Text("Advanced adds words that help transcribe the recordings with this tag.")
            .foregroundStyle(Theme.ink2)
        } else if let marks {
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
    .navigationBarTitleDisplayMode(.inline)
    .navigationDestination(item: $advancedName) { name in
      TagWordsPage(library: library, name: name) { tag in
        advancedName = nil
        change { try put(tag) }
      }
    }
  }

  /// Offer to make `tag`, at once or with words.
  private func creation(of tag: Tag) -> some View {
    let layout = typeSize.sideBySide(spacing: Theme.Distance.besideText)
    return layout {
      Button(action: putTyped) {
        Label("Create \(quoted(tag.name))", systemImage: "plus")
          .frame(maxWidth: .infinity, minHeight: Theme.Distance.touchTarget, alignment: .leading)
          .contentShape(.rect)
      }
      Button {
        isTyping = false
        advancedName = tag.name
      } label: {
        Text("Advanced")
          .frame(minHeight: Theme.Distance.touchTarget)
          .contentShape(.rect)
      }
      .accessibilityHint("Makes the tag with words that help transcribe")
    }
    // Each is a button of its own, and not the row.
    .buttonStyle(.borderless)
    .listRowInsets(.vertical, 0)
  }

  /// Show `tag` with a mark that says whether everything it is chosen for has it or only some.
  private func row(for tag: Tag) -> some View {
    let spread = spread(tag.id)
    return Button {
      change { try toggle(tag) }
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
      try put(library.tag(named: typed))
      // Submitting takes the keyboard away.
      isTyping = true
    }
  }

  /// Make a `change` to what is picked, and clear what is typed unless it may have to be tried
  /// again.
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

/// Say which Tags are picked for something that is yet to be made, as a row of a form that leads to
/// where they are picked. The form has to be in a `NavigationStack`.
struct TagsRow: View {
  let library: Library<SpeechModel>
  @Binding var picked: Set<Tag.ID>

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let names = library.tags.filter { picked.contains($0.id) }.map(\.name)
    let layout = typeSize.sideBySide(spacing: Theme.Distance.besideText)
    NavigationLink {
      TagPicker(
        library: library,
        spread: { picked.contains($0) ? .all : .none },
        toggle: { tag in
          if picked.remove(tag.id) == nil { picked.insert(tag.id) }
        },
        put: { picked.insert($0.id) }
      )
      .navigationTitle("Tags")
    } label: {
      layout {
        SettingLabel(title: "Tags", symbol: "tag")
          .layoutPriority(1)
        // Each is isolated from the next, for Hebrew and English ones not to be mixed up.
        Text(names.isEmpty ? "None" : names.map { isolated($0) }.joined(separator: ", "))
          .foregroundStyle(Theme.ink2)
          .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
          .frame(
            maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
      }
      .font(Theme.Style.body)
    }
    .accessibilityElement(children: .combine)
  }
}
