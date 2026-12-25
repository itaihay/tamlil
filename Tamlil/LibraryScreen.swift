import SwiftUI
import TamlilCore
import TamlilEngine
import UniformTypeIdentifiers

/// List the Entries of the Library, and let a person add a Recording to it
/// from Files.
struct LibraryScreen: View {
  /// Something the person has to be told about a file they added.
  private struct Notice: Identifiable {
    let id = UUID()
    let text: String

    /// The Entry that already holds the file, if that is what it is about.
    var existing: Entry.ID?
  }

  let library: Library<SpeechModel>

  /// Whether another screen lies above this one, which the files picker would
  /// hide.
  let isCovered: Bool

  /// Called when the person goes on to add a file.
  let onAddFile: () -> Void

  @State private var isChoosing = false

  /// How many files are being copied into the Library.
  @State private var additionsUnderway = 0

  @State private var notices: [Notice] = []

  /// The Entry the person has just jumped to.
  @State private var highlighted: Entry.ID?

  var body: some View {
    NavigationStack {
      ScrollViewReader { list in
        List(library.entries) { entry in
          NavigationLink(value: entry.id) { EntryRow(entry: entry) }
            .listRowBackground(entry.id == highlighted ? Color.accentColor.opacity(0.25) : nil)
        }
        .overlay {
          if library.entries.isEmpty { emptyLibrary }
        }
        .safeAreaInset(edge: .bottom) { controls(for: list) }
      }
      .navigationTitle("Library")
      .navigationDestination(for: Entry.ID.self) { EntryScreen(library: library, id: $0) }
    }
    .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.mpeg4Audio, .mp3, .wav]) {
      result in
      guard case .success(let recording) = result else { return }
      Task { await add(recording) }
    }
    .onChange(of: isCovered) {
      if isCovered { isChoosing = false }
    }
    .task(id: highlighted) {
      guard highlighted != nil else { return }
      // Cancelled when another Entry is highlighted, which then has its own
      // two seconds.
      guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      withAnimation { highlighted = nil }
    }
  }

  private var emptyLibrary: some View {
    ContentUnavailableView(
      "No Recordings", systemImage: "waveform",
      description: Text("Tap Add File to transcribe a recording and keep it here."))
  }

  /// Offer **Add File**, below whatever there is to say about files already
  /// added.
  private func controls(for list: ScrollViewProxy) -> some View {
    VStack(spacing: 12) {
      ForEach(notices) { notice in
        NoticeLine(text: notice.text) {
          dismiss(notice)
        } actions: {
          if let existing = notice.existing {
            Button("Jump to Entry") {
              dismiss(notice)
              highlighted = existing
              withAnimation { list.scrollTo(existing, anchor: .center) }
            }
          }
        }
      }
      if additionsUnderway > 0 {
        ProgressView("Adding…")
      }
      Button("Add File") {
        notices = []
        onAddFile()
        isChoosing = true
      }
      .buttonStyle(.borderedProminent)
    }
    .frame(maxWidth: .infinity)
    .padding()
    .background(.bar)
  }

  private func dismiss(_ notice: Notice) {
    notices.removeAll { $0.id == notice.id }
  }

  /// Add `recording` to the Library, and say so if nothing new was saved.
  private func add(_ recording: URL) async {
    additionsUnderway += 1
    defer { additionsUnderway -= 1 }

    let name = recording.deletingPathExtension().lastPathComponent
    switch await library.add(recording) {
    case .added:
      break
    case .alreadySaved(let entry):
      notices.append(
        Notice(
          text: entry.name == name
            ? "“\(name)” is already in the Library."
            : "“\(name)” is already in the Library, as “\(entry.name)”.",
          existing: entry.id))
    case .failed(let failure):
      notices.append(Notice(text: "“\(name)” wasn't added. \(failure.message)"))
    }
  }
}

/// Show one Entry in the list: its name, when it was added, and where its
/// Transcription stands.
private struct EntryRow: View {
  let entry: Entry

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(entry.name)
      HStack {
        Text(entry.dateAdded, format: .dateTime.day().month().year().hour().minute())
        Spacer()
        Text(entry.state.label)
      }
      .font(.footnote)
      .foregroundStyle(.secondary)
      if entry.state == .transcribing {
        ProgressView(value: entry.progress)
      }
    }
  }
}

extension Entry.State {
  /// The word or two that a row shows for this state.
  fileprivate var label: String {
    switch self {
    case .waiting: "Waiting"
    case .transcribing: "Transcribing…"
    case .finished: "Finished"
    case .failed: "Failed"
    case .cancelled: "Cancelled"
    case .interrupted: "Interrupted"
    }
  }
}
