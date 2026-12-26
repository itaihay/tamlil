import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the Library, or above it a Recording shared from another app, and
/// below either what is playing on another screen and whatever has to be seen on
/// every one.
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

  /// The Entry whose screen is in view in the Library.
  @State private var shownEntry: Entry.ID?

  /// Whether the person is asked if the shared Recording may be closed.
  @State private var isConfirmingClosing = false

  /// What they were last asked. It outlasts the question, which would otherwise
  /// lose its name while it disappears.
  @State private var closingQuestion: ClosingQuestion?

  var body: some View {
    VStack(spacing: 0) {
      // Laid over the Library rather than presented, because a presentation
      // is lost when the files picker is still on its way out.
      ZStack {
        LibraryScreen(
          library: library, player: player, isCovered: shared != nil,
          renameFailure: $renameFailure, highlighted: $highlighted, entryToOpen: $entryToOpen,
          shownEntry: $shownEntry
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
          .background(.background)
        }
      }
      .frame(maxHeight: .infinity)

      // Below the screens and not over them, so that it covers nothing they show.
      if let playing = player.current, playing != shownRecording {
        PlayingBar(
          player: player, recording: playing, name: name(of: playing), open: opening(playing)
        )
        .padding(.top, 8)
      }

      footer
    }
    .alert(
      "Close “\(closingQuestion?.name ?? "")”?", isPresented: $isConfirmingClosing,
      presenting: closingQuestion
    ) { question in
      Button("Close", role: .destructive) { open(question.entry) }
      Button("Cancel", role: .cancel) {}
    } message: { question in
      Text(
        question.text == .beingRecognized
          ? "It is still being transcribed. Its text will be lost."
          : "Its transcript isn't saved to the Library, and will be lost.")
    }
    // Asked on appearing too, for a Recording whose sharing launched the app.
    .onChange(of: sharedRecordings.arrivals, initial: true) { openArrivals() }
  }

  /// Say what matters on every screen: a refused Recording, an Entry that
  /// could not be renamed, a shared Recording that could not be saved, a speech
  /// model that is not ready, and the credit its CC-BY-4.0 licence requires.
  private var footer: some View {
    VStack(spacing: 8) {
      // A line rather than an alert, because an alert cannot appear while
      // the screen is presenting something else, and a refusal that goes
      // unseen looks like a Recording that was lost.
      if hasRefused {
        NoticeLine(text: TranscriptionFailure.alreadyTranscribing.message) { hasRefused = false }
      }
      if let renameFailure {
        NoticeLine(text: renameFailure) { self.renameFailure = nil }
      }
      if let saveFailure {
        NoticeLine(text: saveFailure) { self.saveFailure = nil }
      }
      if loader.status != .loaded {
        Text(loader.status.message)
          .font(.callout)
          .foregroundStyle(loader.status == .failed ? .red : .secondary)
      }
      Link(ModelCredit.speechModel.notice, destination: ModelCredit.speechModel.page)
        .font(.footnote)
        // Beyond this it would take the room of the text above it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding([.horizontal, .bottom])
    .padding(.top, 8)
  }

  /// The Recording whose own screen is in view, which has its player.
  private var shownRecording: PlayableRecording? {
    if let shared { return .shared(shared.recording) }
    return shownEntry.map { .entry($0) }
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

/// Tell the person something that stays until they dismiss it, with an
/// optional way of acting on it.
struct NoticeLine<Actions: View>: View {
  let text: String
  let dismiss: () -> Void
  @ViewBuilder let actions: Actions

  var body: some View {
    HStack(spacing: 12) {
      Text(text)
        .foregroundStyle(.red)
        .frame(maxWidth: .infinity, alignment: .leading)
      actions
      Button("Dismiss", systemImage: "xmark", action: dismiss)
        .labelStyle(.iconOnly)
    }
    .font(.callout)
    .multilineTextAlignment(.leading)
    .buttonStyle(.borderless)
  }
}

extension NoticeLine where Actions == EmptyView {
  init(text: String, dismiss: @escaping () -> Void) {
    self.init(text: text, dismiss: dismiss) { EmptyView() }
  }
}
