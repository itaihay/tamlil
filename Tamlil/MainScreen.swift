import SwiftUI
import TamlilCore
import TamlilEngine

/// Show the Library, or above it a Recording shared from another app, and
/// below either whatever has to be seen on every screen.
struct MainScreen: View {
  let library: Library<SpeechModel>
  let loader: ModelLoader<Transcriber<SpeechModel>>
  let sharedRecordings: SharedRecordings

  /// The shared Recording on screen, until the person is done with it.
  @State private var shared: URL?

  /// Whether the shared Recording on screen has yet to be transcribed.
  @State private var isTranscribingShared = false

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
            recording: shared, library: library, sharedRecordings: sharedRecordings,
            isTranscribing: $isTranscribingShared, saveFailure: $saveFailure,
            close: { closeShared() }
          ) { entry in
            closeShared()
            highlighted = entry
          }
          // Another Recording gets a screen and a Transcription of its own.
          .id(shared)
          .background(.background)
        }
      }
      .frame(maxHeight: .infinity)

      footer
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
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding([.horizontal, .bottom])
    .padding(.top, 8)
  }

  /// Open each Recording that another app has shared, or refuse it when it
  /// would have to wait for another Transcription.
  private func openArrivals() {
    for recording in sharedRecordings.takeArrivals() {
      if isBusy {
        sharedRecordings.discard(recording)
        hasRefused = true
      } else {
        closeShared()
        hasRefused = false
        isTranscribingShared = true
        shared = recording
      }
    }
  }

  /// Take the shared Recording off the screen, if there is one, and let its
  /// held copy go.
  private func closeShared() {
    if let shared { sharedRecordings.discard(shared) }
    shared = nil
    isTranscribingShared = false
    saveFailure = nil
  }

  /// Whether a Recording is being transcribed or waiting to be.
  ///
  /// The screens are asked as well as the transcriber, because a
  /// Transcription started an instant ago may not have reached it yet.
  private var isBusy: Bool {
    // Without a speech model nothing is going to end, and the shared
    // Recording's own screen says what is wrong.
    if loader.status == .failed { return false }
    return isTranscribingShared || library.isUnderway || loader.model?.isTranscribing == true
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
