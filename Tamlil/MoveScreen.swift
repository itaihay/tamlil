import SwiftUI
import TamlilCore
import TamlilEngine

/// Let the person go through their Folders, and make new ones, to choose where
/// to put what they are moving. It is made to be a sheet.
struct MoveScreen: View {
  let library: Library<SpeechModel>
  let contents: Set<LibraryContent>

  /// The places `contents` are in. If there is only one, moving them there would
  /// do nothing.
  let origins: Set<Folder.ID?>

  /// Called with the place the person chose.
  let move: (Folder.ID?) -> Void

  /// Called when the person backs out.
  let cancel: () -> Void

  /// The Folders opened so far, one inside the other.
  @State private var path: [Folder.ID] = []

  /// Whether the person is asked to name a new Folder. The question is this screen's
  /// own, since the one below cannot ask anything while this is a sheet above it.
  @State private var isNaming = false

  /// Whether they are asked for another name, after one was refused.
  @State private var isNamingAgain = false

  /// The name as edited in the dialog.
  @State private var newName = ""

  /// Why the name in the dialog could not be given, if it was tried.
  @State private var nameRefusal: FolderFailure?

  var body: some View {
    NavigationStack(path: $path) {
      list(of: nil)
        .navigationDestination(for: Folder.ID.self) { list(of: $0) }
    }
    .modifier(nameDialog(isPresented: $isNaming, next: $isNamingAgain))
    .modifier(nameDialog(isPresented: $isNamingAgain, next: $isNaming))
  }

  /// Make the dialog that names a new Folder, open while `isPresented` is true. If the
  /// name is refused, the one behind `next` takes over.
  private func nameDialog(isPresented: Binding<Bool>, next: Binding<Bool>) -> NameDialog {
    NameDialog(
      title: "New Folder", isPresented: isPresented, name: $newName,
      refusal: nameRefusal?.message
    ) {
      next.wrappedValue = !makeFolder()
    }
  }

  /// Make a Folder of the name in the dialog in the place that is open, and open it,
  /// since it is most likely where things are to go. Return false if it cannot have
  /// that name.
  private func makeFolder() -> Bool {
    do throws(FolderFailure) {
      let made = try library.makeFolder(named: newName, in: path.last)
      path.append(made)
      return true
    } catch {
      nameRefusal = error
      return false
    }
  }

  private func list(of place: Folder.ID?) -> some View {
    // A Folder that is being moved is not offered, nor, since it cannot be
    // opened here, is anything inside it.
    let folders = library.folders(in: place).filter { !contents.contains(.folder($0.id)) }
    let placeName = library.title(of: place)
    return List {
      Section {
        ForEach(folders) { folder in
          NavigationLink(value: folder.id) { row(for: folder) }
        }
      } header: {
        Text(placeName)
          .foregroundStyle(Theme.ink2)
          .textCase(nil)
      }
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
      Button {
        move(place)
      } label: {
        // Isolated, or a Hebrew name with English in it would be mixed up with the rest.
        Text("Move to \u{2068}\(placeName)\u{2069}")
          .font(Theme.Style.entryName)
          .frame(maxWidth: .infinity)
      }
      .accessibilityLabel("Move to \(placeName)")
      .buttonStyle(ProminentButtonStyle())
      .controlSize(.large)
      .disabled(origins == [place])
      .padding(Theme.Distance.inset)
      .background(Theme.raised)
    }
    .navigationTitle(
      moveText(entries: contents.entries.count, folders: contents.folders.count))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
      ToolbarItem(placement: .primaryAction) {
        Button("New Folder", systemImage: "folder.badge.plus") {
          newName = ""
          nameRefusal = nil
          isNaming = true
        }
      }
    }
  }

  /// Show one Folder with how many Entries it holds.
  private func row(for folder: Folder) -> some View {
    HStack(spacing: Theme.Distance.besideText) {
      FolderLabel(name: folder.name)
      Spacer(minLength: 0)
      Text(folder.isEmpty ? "Empty" : folder.entryCount.formatted())
        .foregroundStyle(Theme.ink2)
        .layoutPriority(1)
        .accessibilityLabel(folder.isEmpty ? "Empty" : folder.recordingCountText)
    }
    .accessibilityElement(children: .combine)
  }
}
