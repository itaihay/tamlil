import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the Library, open in it the page of each Recording that is shared from another app, and
/// hand it what has to be seen on every screen: the notices, and what is playing.
struct MainScreen: View {
  @Environment(ModelDownload.self) private var summaryModel

  let library: Library<SpeechModel>
  let unsaved: UnsavedRecordings<SpeechModel>
  let loader: ModelLoader<Transcriber<SpeechModel>>
  let player: Player

  /// Whether a shared Recording was refused, and the person has yet to
  /// dismiss the message or go on to another Recording.
  @State private var hasRefused = false

  /// Why an Entry kept its old name, until the person dismisses the message or
  /// goes on to rename again.
  @State private var renameFailure: String?

  /// What could not be done with the Recordings that were shared, until the person dismisses
  /// the message or tries again.
  @State private var unsavedNotices: [Notice] = []

  /// The Entry the Library is to show in its list, for a moment.
  @State private var highlighted: Entry.ID?

  /// The Recording whose page the Library is to open, for as long as it takes to do so.
  @State private var recordingToOpen: UUID?

  /// The Recording that has just arrived, whose page the Library is to open whatever the person
  /// is doing, for as long as it takes to do so.
  @State private var arrived: UnsavedRecording.ID?

  var body: some View {
    LibraryScreen(
      library: library, unsaved: unsaved, player: player, loader: loader,
      renameFailure: $renameFailure, unsavedNotices: $unsavedNotices,
      highlighted: $highlighted, recordingToOpen: $recordingToOpen, arrived: $arrived
    ) {
      hasRefused = false
    }
    .background(Theme.paper)
    .environment(\.notices, notices)
    .environment(
      \.playing,
      Playing(player: player, name: name(of:), open: { recordingToOpen = $0.id })
    )
    .announcing(notices)
    .askingToDownload(summaryModel)
    // Asked on appearing too, for a Recording whose sharing launched the app.
    .onChange(of: unsaved.arrivals, initial: true) { openArrivals() }
  }

  /// Say what matters on every screen: a refused Recording, an Entry that could not
  /// be renamed, and what could not be done with the Recordings that were shared.
  private var notices: [NoticeContent] {
    var notices: [NoticeContent] = []
    if hasRefused {
      notices.append(
        NoticeContent(
          id: "refused", text: TranscriptionFailure.alreadyTranscribing.message,
          dismiss: { hasRefused = false }))
    }
    if let renameFailure {
      notices.append(
        NoticeContent(
          id: "not renamed: \(renameFailure)", text: renameFailure,
          dismiss: { self.renameFailure = nil }))
    }
    for notice in unsavedNotices where isStillSo(notice) {
      notices.append(
        notice.content(
          in: library, jump: { highlighted = $0 },
          dismiss: { unsavedNotices.removeAll { $0.id == notice.id } }))
    }
    return notices
  }

  /// Whether what `notice` is about is still there.
  private func isStillSo(_ notice: Notice) -> Bool {
    if let id = notice.reason.unsaved {
      unsaved.recordings.contains { $0.id == id }
    } else if let id = notice.reason.entry {
      library.entries.contains { $0.id == id }
    } else {
      true
    }
  }

  private func name(of playable: PlayableRecording) -> String {
    OpenRecording(playable.id, in: library, or: unsaved)?.recording.name ?? ""
  }

  /// Open the page of each Recording that another app has shared, or say why there is none.
  private func openArrivals() {
    for arrival in unsaved.takeArrivals() {
      switch arrival {
      case .kept(let id):
        hasRefused = false
        arrived = id
      case .notKept(let name): unsavedNotices.append(Notice(name: name, reason: .notKept))
      case .refused: hasRefused = true
      }
    }
  }
}

extension PlayableRecording {
  /// The id of the Entry or of the Unsaved Recording.
  fileprivate var id: UUID {
    switch self {
    case .entry(let id), .unsaved(let id): id
    }
  }
}
