import SwiftUI
import TamlilCore
import TamlilEngine

/// Let the person go through their Folders, and make new ones, to choose where
/// to put what they are moving.
struct MoveScreen: View {
  let library: Library<SpeechModel>
  let contents: Set<LibraryContent>

  /// The places `contents` are in. If there is only one, moving them there would
  /// do nothing.
  let origins: Set<Folder.ID?>

  /// The Folders opened so far, one inside the other.
  @Binding var path: [Folder.ID]

  /// Called when the person asks for a new Folder in the place that is open.
  let makeFolder: (Folder.ID?) -> Void

  /// Called with the place the person chose.
  let move: (Folder.ID?) -> Void

  /// Called when the person backs out.
  let cancel: () -> Void

  var body: some View {
    NavigationStack(path: $path) {
      list(of: nil)
        .navigationDestination(for: Folder.ID.self) { list(of: $0) }
    }
  }

  private func list(of place: Folder.ID?) -> some View {
    // A Folder that is being moved is not offered, nor, since it cannot be
    // opened here, is anything inside it.
    let folders = library.folders(in: place).filter { !contents.contains(.folder($0.id)) }
    return List(folders) { folder in
      NavigationLink(value: folder.id) { FolderLabel(name: folder.name) }
        .sheetCells()
    }
    .sheetBackground()
    .overlay {
      if folders.isEmpty {
        ContentUnavailableView("No Folders", systemImage: "folder")
          .inks()
      }
    }
    .noticesAtTop(isOnRaised: true)
    .safeAreaInset(edge: .bottom) {
      Button("Move Here") { move(place) }
        .buttonStyle(ProminentButtonStyle())
        .disabled(origins == [place])
        .frame(maxWidth: .infinity)
        .padding(Theme.Distance.inset)
        .background(Theme.raised)
    }
    .navigationTitle(library.title(of: place))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
      ToolbarItem(placement: .primaryAction) {
        Button("New Folder", systemImage: "folder.badge.plus") { makeFolder(place) }
      }
    }
  }
}
