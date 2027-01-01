import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the Library, open in it each Recording that is shared from another app, and
/// hand it what has to be seen on every screen: the notices, and what is playing.
struct MainScreen: View {
  @Environment(SummaryModels.self) private var summaryModels

  let library: Library<SpeechModel>
  let unsaved: UnsavedRecordings<SpeechModel>
  let loader: ModelLoader<Transcriber<SpeechModel>>
  let player: Player

  /// Why an Entry kept its old name, until the person dismisses the message or
  /// goes on to rename again.
  @State private var renameFailure: String?

  /// What could not be done with the Recordings that were shared, until the person dismisses
  /// the message or tries again.
  @State private var unsavedNotices: [Notice] = []

  /// The Recording whose page the Library is to open, for as long as it takes to do so.
  @State private var recordingToOpen: UUID?

  /// The Recording that has just arrived, or the one that was there with the same audio, which the
  /// Library is to open whatever the person is doing, for as long as it takes to do so.
  @State private var arrived: UUID?

  var body: some View {
    LibraryScreen(
      library: library, unsaved: unsaved, player: player, loader: loader,
      renameFailure: $renameFailure, unsavedNotices: $unsavedNotices,
      recordingToOpen: $recordingToOpen, arrived: $arrived
    )
    .background(Theme.paper)
    .environment(\.notices, notices)
    .environment(
      \.playing,
      Playing(player: player, name: name(of:), open: { recordingToOpen = $0.id })
    )
    .announcing(notices)
    .askingToDownload(summaryModels.chosen)
    // Asked on appearing too, for a Recording whose sharing launched the app.
    .onChange(of: unsaved.arrivals, initial: true) { openArrivals() }
  }

  /// Say what matters on every screen: an Entry that could not be renamed, and what could not
  /// be done with the Recordings that were shared.
  private var notices: [NoticeContent] {
    var notices: [NoticeContent] = []
    if let renameFailure {
      notices.append(
        NoticeContent(
          id: "not renamed: \(renameFailure)", text: renameFailure,
          dismiss: { self.renameFailure = nil }))
    }
    for notice in unsavedNotices where isStillSo(notice) {
      notices.append(
        notice.content(
          in: library, dismiss: { unsavedNotices.removeAll { $0.id == notice.id } }))
    }
    return notices
  }

  /// Whether what `notice` is about is still there.
  private func isStillSo(_ notice: Notice) -> Bool {
    guard let ids = notice.reason.unsaved else { return true }
    return unsaved.recordings.contains { ids.contains($0.id) }
  }

  private func name(of playable: PlayableRecording) -> String {
    OpenRecording(playable.id, in: library, or: unsaved)?.recording.name ?? ""
  }

  /// Open each Recording that another app has shared, which is the one there was if Tamlil had the
  /// same audio, or say why there is none. Of several at once that is the last, but none takes the
  /// place of one whose options are to be chosen.
  private func openArrivals() {
    var next = arrived.flatMap { OpenRecording($0, in: library, or: unsaved) }
    for arrival in unsaved.takeArrivals() {
      switch arrival {
      case .kept(let id):
        if next?.opensOptions != true { next = OpenRecording(id, in: library, or: unsaved) }
      case .notKept(let name): unsavedNotices.append(Notice(name: name, reason: .notKept))
      }
    }
    if let next { arrived = next.id }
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
