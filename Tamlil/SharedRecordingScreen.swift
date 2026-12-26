import SwiftUI
import TamlilCore
import TamlilEngine

/// The text of a shared Recording that is not in the Library, and is lost when its
/// screen closes.
enum UnsavedText {
  case beingRecognized
  case finished
}

/// Follow the Transcription of one Recording shared from another app on the page an Entry
/// has, and show its Transcript there with the options chosen last and a button that saves
/// both to the Library. Unless it is used nothing is saved (ADR 0003). Meanwhile and
/// after, the Recording can be played.
struct SharedRecordingScreen: View {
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

  /// Where its Transcription stands while there is no `transcript`.
  @State private var stage = TranscriptionStage.running(
    TranscriptionUpdate(fraction: 0, text: LiveText()))

  @State private var transcript: Transcript?

  /// What makes and holds the Summary of the Transcript until that is saved, or `nil`
  /// without any speech to summarize.
  @State private var unsavedSummary: UnsavedSummary?
  @State private var isShowingSummary = false

  /// Where the person was in the live text, for the Transcript to open there.
  @State private var readingPlace = ReadingPlace()

  /// Taken from the last choice when the screen appears, and from then on this
  /// Recording's own.
  @State private var options = SharedRecordingOptions()

  @State private var place = PlaceInLibrary.unknown

  /// How long the Recording is, once that is known.
  @State private var length: TimeInterval?

  private var name: String { Entry.firstName(for: recording) }

  private let pageTitle = "Shared Recording"

  private var textAtRisk: UnsavedText? {
    if transcript == nil { return stage.isUnderway ? .beingRecognized : nil }
    return place == .unknown || place == .notSaved ? .finished : nil
  }

  var body: some View {
    NavigationStack {
      content
        .background(Theme.paper)
        .noticesAtTop()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          // Until then the way out is to cancel, which says what becomes of the
          // Transcription.
          if transcript != nil || !stage.isUnderway {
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
    if let transcript {
      TranscriptView(
        name: name, pageTitle: pageTitle, subtitle: place.warning ?? "", transcript: transcript,
        player: player, recording: .shared(recording), file: recording,
        includesTimestamps: options.current.includesTimestamps, openingPlace: readingPlace,
        includeTimestamps: {
          options.current.includesTimestamps = $0
          // During a save there is no Entry yet, and the save sees to it.
          if case .saved(let entry) = place { library.includeTimestamps($0, in: entry) }
        }
      ) {
        heading
      } actions: {
        libraryButton(for: transcript)
        if summarySource != nil {
          // A symbol alone, as Copy and Share are here for want of room.
          Button("Summary", systemImage: "list.bullet.clipboard") { isShowingSummary = true }
            .labelStyle(.iconOnly)
        }
      }
      .sheet(isPresented: $isShowingSummary) {
        if let summarySource {
          SummarySheet(source: summarySource) { isShowingSummary = false }
        }
      }
      .onDisappear {
        // One that is saved, or is just being saved, has gone into the Entry or will.
        if place != .saving { unsavedSummary?.cancel() }
      }
    } else {
      TranscriptionPage(
        name: name, pageTitle: pageTitle, stage: stage,
        player: PlayerView(player: player, recording: .shared(recording), file: recording),
        includesTimestamps: options.current.includesTimestamps, place: $readingPlace,
        cancel: close, tryAgain: nil
      ) {
        heading
      }
    }
  }

  /// The Summary to show: that of the Entry once the Recording has been saved here.
  private var summarySource: SummarySource? {
    guard let unsavedSummary else { return nil }
    if case .saved(let id) = place, let entry = library.entries.first(where: { $0.id == id }) {
      return .entry(entry, in: library)
    }
    return .unsaved(unsavedSummary)
  }

  private var heading: some View {
    RecordingHeading(name: name, details: details)
  }

  /// How long the Recording is, and in violet that it is not saved, as far as either is
  /// so.
  private var details: Text? {
    let known: Text? = length.map { Text(lengthText($0)) }
    let warning: Text? = place.warning.map {
      Text($0)
        .fontWeight(.semibold)
        .foregroundStyle(Theme.violet)
    }
    guard let known, let warning else { return known ?? warning }
    return Text("\(known)\(detailSeparator)\(warning)")
  }

  /// Offer to save the Recording with its `transcript`, or say that it is
  /// saved, or lead to the Entry that held it already.
  private func libraryButton(for transcript: Transcript) -> some View {
    Button {
      switch place {
      case .notSaved: save(transcript)
      case .alreadySaved(let entry): jump(entry)
      case .unknown, .saving, .saved: break
      }
    } label: {
      BarButtonLabel(
        title: place.buttonTitle, symbol: librarySymbol, color: hasBeenSaved ? Theme.ink2 : nil)
    }
    .buttonStyle(ProminentButtonStyle())
    .disabled(!canUseLibraryButton)
  }

  private var librarySymbol: String {
    switch place {
    case .unknown, .notSaved, .saving: "square.and.arrow.down"
    case .saved: "checkmark"
    case .alreadySaved: "arrow.right"
    }
  }

  /// Whether the button says that it is done, which has to be read although there is
  /// nothing left to tap.
  private var hasBeenSaved: Bool {
    if case .saved = place { true } else { false }
  }

  /// Whether there is anything left to do. Saving is not offered while it may yet turn out
  /// to be the wrong button.
  private var canUseLibraryButton: Bool {
    switch place {
    case .notSaved, .alreadySaved: true
    case .unknown, .saving, .saved: false
    }
  }

  /// Find out how long the Recording is, and whether the Library holds it by now.
  private func lookUp() async {
    // One that cannot be read has neither, and its Transcription says why.
    let file = try? await library.examine(recording)
    if let known = file?.length { length = known }
    // Either the Entries have changed and are being searched again, or a save
    // has begun, which itself tells what came of it.
    guard !Task.isCancelled, place != .saving else { return }
    if let found = file?.existing?.id {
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
      recording, with: transcript, summary: unsavedSummary, options: options.current,
      to: library)
    Task { [library, options] in
      switch await saving.value {
      case .added(let entry):
        place = .saved(entry.id)
        AccessibilityNotification.Announcement(place.buttonTitle).post()
        // The timestamps may have been shown or hidden during the save.
        library.includeTimestamps(options.current.includesTimestamps, in: entry.id)
      case .alreadySaved(let entry):
        place = .alreadySaved(entry.id)
      case .failed(let failure):
        place = .notSaved
        saveFailure = "\(quoted(name)) wasn't saved. \(failure.message)"
      }
    }
  }

  /// Show how far the Transcription has got and the text so far, and then how it
  /// ended.
  private func follow() async {
    for await update in transcription.updates { stage = .running(update) }
    switch await transcription.ending {
    case .finished(let transcript):
      unsavedSummary = library.unsavedSummary(of: transcript)
      self.transcript = transcript
    case .failed(let failure):
      stage = .unfinished(failure.standing, symbol: failure.symbol)
    // Only closing this screen cancels.
    case .cancelled: break
    }
  }
}

extension TranscriptionFailure {
  /// The symbol an Entry has that ended this way.
  fileprivate var symbol: String {
    let state: Entry.State = self == .interrupted ? .interrupted : .failed
    return state.symbol ?? "exclamationmark.triangle"
  }
}

/// Hold the options of the Recording on screen, in an object so that a save
/// that outlasts the screen still finds what was chosen last.
@MainActor
@Observable
private final class SharedRecordingOptions {
  var current = TranscriptionOptions.lastChosen
}
