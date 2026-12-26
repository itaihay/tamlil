import SwiftUI
import TamlilCore
import TamlilEngine

/// The text of a shared Recording that is not in the Library, and is lost when its
/// screen closes.
enum UnsavedText {
  case beingRecognized
  case finished
}

/// Follow the Transcription of one Recording shared from another app, and show its
/// Transcript with the options chosen last and a button that saves both to the
/// Library. Unless it is used nothing is saved (ADR 0003). Meanwhile and after, the
/// Recording can be played.
struct SharedRecordingScreen: View {
  /// Where the screen stands with the Recording.
  private enum Stage {
    /// The Transcription has got this far.
    case transcribing(TranscriptionUpdate)
    case finished(Transcript)
    case failed(TranscriptionFailure)
  }

  /// What is known of the Recording's place in the Library, which decides the
  /// button shown for it.
  private enum Place: Equatable {
    /// The Library has yet to be searched for it.
    case unknown
    case notSaved
    case saving
    /// The button on this screen made this Entry.
    case saved(Entry.ID)
    /// This Entry was found to hold the same audio.
    case alreadySaved(Entry.ID)
  }

  let recording: URL
  let transcription: Transcription
  let library: Library<SpeechModel>
  let player: Player
  let sharedRecordings: SharedRecordings

  /// Kept up to the text that closing the screen would lose, if any.
  @Binding var unsavedText: UnsavedText?

  /// What the person has to be told when the Recording could not be saved, for
  /// the main screen to show, since this one may be closed by then.
  @Binding var saveFailure: String?

  /// Called when the person cancels, or has finished with the Transcript.
  let close: () -> Void

  /// Called when the person asks to see the Entry that already holds the
  /// Recording, which takes the place of this screen.
  let jump: (Entry.ID) -> Void

  @State private var stage = Stage.transcribing(
    TranscriptionUpdate(fraction: 0, text: LiveText()))

  /// Taken from the last choice when the screen appears, and from then on this
  /// Recording's own.
  @State private var options = SharedRecordingOptions()

  @State private var place = Place.unknown

  private var isTranscribing: Bool {
    if case .transcribing = stage { true } else { false }
  }

  private var name: String { Entry.firstName(for: recording) }

  private var textAtRisk: UnsavedText? {
    switch stage {
    case .transcribing: .beingRecognized
    case .finished: place == .unknown || place == .notSaved ? .finished : nil
    case .failed: nil
    }
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 16) {
        PlayerView(player: player, recording: .shared(recording), file: recording)
        content
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .padding()
      .navigationTitle(name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if !isTranscribing {
          ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
        }
      }
    }
    .onChange(of: textAtRisk, initial: true) { unsavedText = textAtRisk }
    .task { await follow() }
    // Begun beside the Transcription, to be over before it, and repeated
    // whenever an Entry is added or deleted.
    .task(id: library.entries.map(\.id)) { await lookUp() }
  }

  @ViewBuilder private var content: some View {
    switch stage {
    case .transcribing(let update):
      VStack(spacing: 16) {
        ProgressView("Transcribing…", value: update.fraction)
        LiveTextView(text: update.text, includesTimestamps: options.current.includesTimestamps)
        Button("Cancel", role: .cancel, action: close)
          .buttonStyle(.bordered)
      }
    case .finished(let transcript):
      TranscriptView(
        transcript: transcript, player: player, recording: .shared(recording), file: recording,
        includesTimestamps: options.current.includesTimestamps
      ) {
        options.current.includesTimestamps = $0
        // During a save there is no Entry yet, and the save sees to it.
        if case .saved(let entry) = place { library.includeTimestamps($0, in: entry) }
      } actions: {
        libraryButton(for: transcript)
      }
    case .failed(let failure):
      Text(failure.message)
        .multilineTextAlignment(.center)
    }
  }

  /// Offer to save the Recording with its `transcript`, or say that it is
  /// saved, or lead to the Entry that held it already.
  @ViewBuilder private func libraryButton(for transcript: Transcript) -> some View {
    switch place {
    case .unknown, .notSaved:
      Button("Save to Library", systemImage: "square.and.arrow.down") { save(transcript) }
        // Its place is kept, but it is not offered while it may yet turn out
        // to be the wrong button.
        .opacity(place == .notSaved ? 1 : 0)
        .disabled(place != .notSaved)
    case .saving:
      Button("Saving…", systemImage: "square.and.arrow.down") {}
        .disabled(true)
    case .saved:
      Button("Saved to Library", systemImage: "checkmark") {}
        .disabled(true)
    case .alreadySaved(let entry):
      Button("Jump to Entry", systemImage: "arrow.right") { jump(entry) }
    }
  }

  /// Find out whether the Library holds the Recording by now.
  private func lookUp() async {
    let found = await library.entry(holding: recording)?.id
    // Either the Entries have changed and are being searched again, or a save
    // has begun, which itself tells what came of it.
    guard !Task.isCancelled, place != .saving else { return }
    if let found {
      if place != .saved(found) { place = .alreadySaved(found) }
    } else {
      place = .notSaved
    }
  }

  /// Save the Recording with its `transcript` to the Library, which goes on
  /// even if this screen is closed meanwhile.
  private func save(_ transcript: Transcript) {
    guard place == .notSaved else { return }
    place = .saving
    saveFailure = nil
    let saving = sharedRecordings.save(
      recording, with: transcript, options: options.current, to: library)
    Task { [library, options] in
      switch await saving.value {
      case .added(let entry):
        place = .saved(entry.id)
        // The timestamps may have been shown or hidden during the save.
        library.includeTimestamps(options.current.includesTimestamps, in: entry.id)
      case .alreadySaved(let entry):
        place = .alreadySaved(entry.id)
      case .failed(let failure):
        place = .notSaved
        saveFailure = "“\(name)” wasn't saved. \(failure.message)"
      }
    }
  }

  /// Show how far the Transcription has got and the text so far, and then how it
  /// ended.
  private func follow() async {
    for await update in transcription.updates { stage = .transcribing(update) }
    switch await transcription.ending {
    case .finished(let transcript): stage = .finished(transcript)
    case .failed(let failure): stage = .failed(failure)
    // Only closing this screen cancels.
    case .cancelled: break
    }
  }
}

/// Hold the options of the Recording on screen, in an object so that a save
/// that outlasts the screen still finds what was chosen last.
@MainActor
@Observable
private final class SharedRecordingOptions {
  var current = TranscriptionOptions.lastChosen
}
