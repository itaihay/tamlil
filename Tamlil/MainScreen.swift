import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the Library, or above it a Recording shared from another app, and hand
/// either the notices that have to be seen on every screen.
struct MainScreen: View {
  /// A Recording shared from another app, with the Transcription asked for it.
  private struct Shared {
    let recording: URL
    let transcription: Transcription
  }

  let library: Library<SpeechModel>
  let line: Line<SpeechModel>
  let loader: ModelLoader<Transcriber<SpeechModel>>
  let sharedRecordings: SharedRecordings

  /// The shared Recording on screen, until the person is done with it.
  @State private var shared: Shared?

  /// Whether a shared Recording was refused, and the person has yet to
  /// dismiss the message or go on to another Recording.
  @State private var hasRefused = false

  /// Why an Entry kept its old name, until the person dismisses the message or
  /// goes on to rename again.
  @State private var renameFailure: String?

  /// Why a shared Recording was not saved, until the person dismisses the
  /// message, tries again or closes the Recording's screen. It is kept here so
  /// that a save that fails after that is not passed over in silence.
  @State private var saveFailure: String?

  /// The Entry the Library is to show in its list, for a moment.
  @State private var highlighted: Entry.ID?

  var body: some View {
    // Laid over the Library rather than presented, because a presentation
    // is lost when the files picker is still on its way out.
    ZStack {
      LibraryScreen(
        library: library, loader: loader, isCovered: shared != nil,
        renameFailure: $renameFailure, highlighted: $highlighted
      ) {
        hasRefused = false
      }
      .accessibilityHidden(shared != nil)

      if let shared {
        SharedRecordingScreen(
          recording: shared.recording, transcription: shared.transcription, library: library,
          sharedRecordings: sharedRecordings, saveFailure: $saveFailure,
          close: { closeShared() }
        ) { entry in
          closeShared()
          highlighted = entry
        }
        // Another Recording gets a screen of its own.
        .id(shared.recording)
        .background(Theme.paper)
      }
    }
    .background(Theme.paper)
    .environment(\.notices, notices)
    .announcing(notices)
    // Asked on appearing too, for a Recording whose sharing launched the app.
    .onChange(of: sharedRecordings.arrivals, initial: true) { openArrivals() }
  }

  /// Say what matters on every screen: a refused Recording, an Entry that could not
  /// be renamed, and a shared Recording that could not be saved.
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
    if let saveFailure {
      notices.append(
        NoticeContent(
          id: "not saved: \(saveFailure)", text: saveFailure,
          dismiss: { self.saveFailure = nil }))
    }
    return notices
  }

  /// Open each Recording that another app has shared and ask for its Transcription,
  /// or refuse it when it would have to wait for another.
  private func openArrivals() {
    for recording in sharedRecordings.takeArrivals() {
      if line.isBusy {
        sharedRecordings.discard(recording)
        hasRefused = true
      } else {
        closeShared()
        hasRefused = false
        // Asked for here and not by its screen, so that the Line is busy before
        // the next arrival is looked at.
        let transcription = line.transcribe(recording, .atEnd, for: .screen)
        _ = sharedRecordings.hold(recording) { await transcription.ending }
        shared = Shared(recording: recording, transcription: transcription)
      }
    }
  }

  /// Take the shared Recording off the screen, if there is one, cancel its
  /// Transcription if that is still going, and let its held copy go.
  private func closeShared() {
    if let shared {
      shared.transcription.cancel()
      sharedRecordings.discard(shared.recording)
    }
    shared = nil
    saveFailure = nil
  }
}
