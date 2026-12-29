import SwiftUI
import TamlilCore
import TamlilEngine

/// Let the person put Tags on one Recording or several, or take them off, by picking
/// one they already use or typing a name. Each tap takes effect at once.
struct TagsSheet: View {
  let library: Library<SpeechModel>

  /// The Entries, or the one Unsaved Recording.
  let recordings: Set<UUID>

  /// Called when the person is done.
  let close: () -> Void

  var body: some View {
    NavigationStack {
      TagPicker(
        library: library,
        spread: { library.spread(of: $0, over: recordings) },
        marks: library.tags.isEmpty ? nil : tagMarksText(recordings.count),
        // A tap puts it on the rest, or takes it off all of them.
        toggle: { tag in
          if library.spread(of: tag.id, over: recordings) == .all {
            try library.takeTag(tag.id, off: recordings)
          } else {
            try library.putTag(named: tag.name, on: recordings)
          }
        },
        put: { try library.putTag(named: $0.name, on: recordings) }
      )
      .navigationTitle(tagsText(recordings.count))
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
      }
    }
    .presentationDetents([.medium, .large])
  }
}
