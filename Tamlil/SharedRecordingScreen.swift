import SwiftUI
import TamlilCore
import TamlilEngine

/// Transcribe one Recording shared from another app, which starts as soon as
/// this screen appears with the options chosen last, and show its Transcript,
/// with a button that saves both to the Library. Unless it is used nothing is
/// saved (ADR 0003).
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
  let library: Library<SpeechModel>
  let sharedRecordings: SharedRecordings

  /// Set to false once the Transcription has ended, however it ended.
  @Binding var isTranscribing: Bool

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

  private var name: String { Entry.firstName(for: recording) }

  var body: some View {
    NavigationStack {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          if !isTranscribing {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
          }
        }
    }
    // Closing the screen takes this task with it, which is what cancels.
    .task { await transcribe() }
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
        transcript: transcript, includesTimestamps: options.current.includesTimestamps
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
    let saving = sharedRecordings.hold(recording) { [library, recording, options] in
      await library.save(recording, with: transcript, options: options.current)
    }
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

  /// Run the Transcription, in the background too if the person leaves the app,
  /// showing its progress and the text recognized so far as it goes, and its
  /// Transcript once it has finished.
  ///
  /// Once its task is cancelled the main screen belongs to whatever came
  /// next, so from then on this leaves `isTranscribing` alone.
  private func transcribe() async {
    // Each update holds everything the ones before it did, so a screen that
    // falls behind the recognizer skips to the latest instead of queueing
    // them, and the recognizer never waits for the screen.
    let (updates, reports) = AsyncStream.makeStream(
      of: TranscriptionUpdate.self, bufferingPolicy: .bufferingNewest(1))
    let transcription = sharedRecordings.hold(recording) { [recording] in
      await transcript(of: recording, reportingTo: reports)
    }
    let member = SharedTranscriber.continued.add { member in
      member.end(finished: false)
      transcription.cancel()
      stage = .failed(.interrupted)
      isTranscribing = false
    }
    defer { member.end(finished: false) }
    for await update in updates where !Task.isCancelled && !transcription.isCancelled {
      stage = .transcribing(update)
      member.report(update.fraction)
    }
    if Task.isCancelled {
      // At once, and not when the Block in hand has been recognized.
      member.end(finished: false)
      transcription.cancel()
    }

    let result = await transcription.value
    guard !Task.isCancelled, !transcription.isCancelled else { return }
    isTranscribing = false
    switch result {
    case .success(let transcript):
      stage = .finished(transcript)
      member.end(finished: true)
    case .failure(let failure):
      stage = .failed(failure)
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

/// Return the Transcript of `recording`, or why there is none, waiting for
/// the speech model first if it is still loading.
///
/// How far it has got after each Block goes to `reports`, which is finished
/// when the Transcription ends, however it ends.
private func transcript(
  of recording: URL, reportingTo reports: AsyncStream<TranscriptionUpdate>.Continuation
) async -> Result<Transcript, TranscriptionFailure> {
  defer { reports.finish() }
  do {
    let transcriber = try await SharedTranscriber.transcriber()
    return .success(try await transcriber.transcribe(recording, following: { reports.yield($0) }))
  } catch let failure as TranscriptionFailure {
    return .failure(failure)
  } catch {
    return .failure(.unreadableRecording)
  }
}
