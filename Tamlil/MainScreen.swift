import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the Library, or above it a Recording shared from another app, and hand
/// either what has to be seen on every screen: the notices, and what is playing.
struct MainScreen: View {
  /// A Recording shared from another app, with the Transcription asked for it.
  private struct Shared {
    let recording: URL
    let transcription: Transcription
  }

  /// What the person is asked when opening the Entry they asked for would close a
  /// shared Recording and lose its text, as things were when they were.
  private struct ClosingQuestion {
    let entry: Entry.ID

    /// The name of the shared Recording.
    let name: String

    let text: UnsavedText
  }

  @Environment(ModelDownload.self) private var summaryModel

  let library: Library<SpeechModel>
  let line: Line<SpeechModel>
  let loader: ModelLoader<Transcriber<SpeechModel>>
  let player: Player
  let sharedRecordings: SharedRecordings

  /// The shared Recording on screen, until the person is done with it.
  @State private var shared: Shared?

  /// The text that closing the shared Recording on screen would lose, if any.
  @State private var unsavedText: UnsavedText?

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

  /// The Entry the Library is to open, for as long as it takes to do so.
  @State private var entryToOpen: Entry.ID?

  /// Whether the person is asked if the shared Recording may be closed.
  @State private var isConfirmingClosing = false

  /// What they were last asked. It outlasts the question, which would otherwise
  /// lose its name while it disappears.
  @State private var closingQuestion: ClosingQuestion?

  var body: some View {
    // Laid over the Library rather than presented, because a presentation
    // is lost when the files picker is still on its way out.
    ZStack {
      LibraryScreen(
        library: library, player: player, loader: loader, isCovered: shared != nil,
        renameFailure: $renameFailure, highlighted: $highlighted, entryToOpen: $entryToOpen
      ) {
        hasRefused = false
      }
      .accessibilityHidden(shared != nil)

      if let shared {
        SharedRecordingScreen(
          recording: shared.recording, transcription: shared.transcription, library: library,
          player: player, sharedRecordings: sharedRecordings, unsavedText: $unsavedText,
          saveFailure: $saveFailure,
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
    .environment(\.playing, Playing(player: player, name: name(of:), open: opening(_:)))
    .announcing(notices)
    .alert(
      "Close \(quoted(closingQuestion?.name ?? ""))?", isPresented: $isConfirmingClosing,
      presenting: closingQuestion
    ) { question in
      Button("Close", role: .destructive) { open(question.entry) }
      Button("Cancel", role: .cancel) {}
    } message: { question in
      switch question.text {
      case .beingRecognized: Text("It is still being transcribed. Its text will be lost.")
      case .finished: Text("Its transcript isn't saved to the Library, and will be lost.")
      case .summary: Text("Its summary isn't saved to the Library, and will be lost.")
      }
    }
    .askingToDownload(summaryModel)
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

  private func name(of recording: PlayableRecording) -> String {
    switch recording {
    case .entry(let id): library.entries.first { $0.id == id }?.name ?? ""
    case .shared(let file): Entry.firstName(for: file)
    }
  }

  /// Return what opens the screen of `recording`, or `nil` if it has none now, as
  /// for a shared Recording that is closed and still being saved.
  private func opening(_ recording: PlayableRecording) -> (() -> Void)? {
    guard case .entry(let id) = recording else { return nil }
    return {
      if let shared, let unsavedText {
        closingQuestion = ClosingQuestion(
          entry: id, name: Entry.firstName(for: shared.recording), text: unsavedText)
        isConfirmingClosing = true
      } else {
        open(id)
      }
    }
  }

  /// Open the Entry `id`, in place of the shared Recording if one is on screen.
  private func open(_ id: Entry.ID) {
    if shared != nil { closeShared() }
    entryToOpen = id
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
    unsavedText = nil
    isConfirmingClosing = false
    saveFailure = nil
  }
}
