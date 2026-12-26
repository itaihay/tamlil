import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the Library, or above it a Recording shared from another app, and
/// below either whatever has to be seen on every screen.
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
    VStack(spacing: 0) {
      // Laid over the Library rather than presented, because a presentation
      // is lost when the files picker is still on its way out.
      ZStack {
        LibraryScreen(
          library: library, isCovered: shared != nil, renameFailure: $renameFailure,
          highlighted: $highlighted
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
      .frame(maxHeight: .infinity)

      footer
    }
    .background(Theme.paper)
    // Asked on appearing too, for a Recording whose sharing launched the app.
    .onChange(of: sharedRecordings.arrivals, initial: true) { openArrivals() }
  }

  /// Say what matters on every screen: a refused Recording, an Entry that
  /// could not be renamed, a shared Recording that could not be saved, a speech
  /// model that is not ready, and the credit its CC-BY-4.0 licence requires.
  private var footer: some View {
    VStack(spacing: Theme.Distance.close) {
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
          .font(Theme.Style.notice)
          .foregroundStyle(loader.status == .failed ? Theme.warning : Theme.ink2)
      }
      Link(ModelCredit.speechModel.notice, destination: ModelCredit.speechModel.page)
        .font(Theme.Style.small)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding([.horizontal, .bottom], Theme.Distance.inset)
    .padding(.top, Theme.Distance.close)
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

/// Tell the person something that stays until they dismiss it, with an
/// optional way of acting on it.
struct NoticeLine<Actions: View>: View {
  let text: String
  let dismiss: () -> Void
  @ViewBuilder let actions: Actions

  var body: some View {
    HStack(spacing: Theme.Distance.besideText) {
      Text(text)
        .foregroundStyle(Theme.warning)
        .frame(maxWidth: .infinity, alignment: .leading)
      actions
      Button("Dismiss", systemImage: "xmark", action: dismiss)
        .labelStyle(.iconOnly)
    }
    .font(Theme.Style.notice)
    .multilineTextAlignment(.leading)
    .buttonStyle(.borderless)
  }
}

extension NoticeLine where Actions == EmptyView {
  init(text: String, dismiss: @escaping () -> Void) {
    self.init(text: text, dismiss: dismiss) { EmptyView() }
  }
}
