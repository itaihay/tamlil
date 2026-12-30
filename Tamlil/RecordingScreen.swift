import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

/// Show one Recording, that of an Entry or an Unsaved Recording: its player, and below it its
/// Transcript, or where its Transcription stands, and what can be done about it.
///
/// An Unsaved Recording can be saved and dismissed here. Once it is saved, this goes on as the
/// page of its Entry, with nothing moved.
struct RecordingScreen: View {
  let library: Library<SpeechModel>
  let unsaved: UnsavedRecordings<SpeechModel>
  let player: Player
  let id: UUID

  /// The words to open its Transcript or its Summary at, if the person came from a
  /// search that found them there.
  let openingWords: OpeningWords?

  /// Whether no other page lies above it, which a sheet of its own would hide.
  let isOnTop: Bool

  /// How many Recordings have arrived, each of which closes a sheet that is open, also when this
  /// is the page it leads to.
  let arrivalCount: Int

  /// Called when the person asks to rename the Entry.
  let onRename: (Entry) -> Void

  /// Called when the person asks to put Tags on the Recording or take them off.
  let onTag: () -> Void

  /// Called when the person asks to start the Transcription, whose options are still to be chosen.
  let onStart: () -> Void

  /// Called when the person asks to save the Unsaved Recording, or to dismiss it.
  let onSave: () -> Void
  let onDismiss: () -> Void

  @Environment(SpeechModels.self) private var models

  /// Whether its Transcription was on this page before the Transcript was, which then opens
  /// at its top.
  @State private var hasShownTranscription = false

  /// Whether the person is asked how many Speakers there are, before they are detected.
  @State private var isAskingForSpeakers = false

  var body: some View {
    // Looked up in both places here and not in a branch for each, or the page would be made
    // anew when the Recording is saved.
    if let open = OpenRecording(id, in: library, or: unsaved),
      let audio = open.keeper.audio(of: id)
    {
      let recording = open.recording
      let changes = RecordingHeading.Changes(
        rename: open.entry.map { entry in { onRename(entry) } }, tag: onTag)
      let canDetectSpeakers = open.entry?.canDetectSpeakers == true
      let detectSpeakers: (() -> Void)? =
        canDetectSpeakers ? { startDetectingSpeakers(of: open) } : nil

      Group {
        if let stage = open.stage {
          TranscriptionPage(
            name: recording.name, pageTitle: open.pageTitle, stage: stage,
            player: PlayerView(player: player, recording: open.playable, file: audio),
            cancel: { open.keeper.cancel(id) }, start: onStart,
            tryAgain: recording.canBeTriedAgain ? { open.keeper.tryAgain(id) } : nil,
            save: open.canBeSaved ? onSave : nil
          ) {
            OpenHeading(library: library, open: open, changes: changes)
          }
          .onAppear { hasShownTranscription = true }
        } else {
          SavedTranscript(
            library: library, player: player, open: open, audio: audio,
            openingWords: openingWords, isOnTop: isOnTop, arrivalCount: arrivalCount,
            opensAtTop: hasShownTranscription, changes: changes, detectSpeakers: detectSpeakers,
            onSave: onSave)
        }
      }
      .sheet(isPresented: $isAskingForSpeakers) {
        DetectSpeakersSheet {
          // The button can be tapped while the sheet closes.
          guard isAskingForSpeakers else { return }
          isAskingForSpeakers = false
          library.detectSpeakers(of: id, atMost: $0)
        } close: {
          isAskingForSpeakers = false
        }
      }
      .onChange(of: isOnTop) {
        if !isOnTop { isAskingForSpeakers = false }
      }
      .onChange(of: arrivalCount) { isAskingForSpeakers = false }
      // They may have been asked for elsewhere, or the Recording is transcribed again.
      .onChange(of: canDetectSpeakers) {
        if !canDetectSpeakers { isAskingForSpeakers = false }
      }
      .toolbar {
        if !open.isSaved {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Dismiss", systemImage: "trash", action: onDismiss)
              .tint(Theme.danger)
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Menu("More", systemImage: "ellipsis") {
            // What tapping the name offers, for when it is scrolled away.
            ChangeButtons(changes: changes)
            if recording.state == .finished {
              Section {
                if let detectSpeakers {
                  Button("Detect Speakers", systemImage: "person.2", action: detectSpeakers)
                }
                Button("Transcribe Again", systemImage: "arrow.clockwise") {
                  transcribeAgain(open)
                }
                .disabled(recording.isUnderway || recording.anotherTranscription.isUnderway)
              }
            }
          }
        }
      }
      .background(Theme.paper)
      .noticesAtTop()
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

extension RecordingScreen {
  /// Detect the Speakers of the `open` Entry once the person has said how many there are. If that
  /// was asked for before and did not come about, it starts at once with the number chosen then.
  private func startDetectingSpeakers(of open: OpenRecording) {
    if open.recording.speakers == nil {
      isAskingForSpeakers = true
    } else {
      library.detectSpeakers(of: id)
    }
  }

  /// Transcribe the `open` Recording again with the model whose Transcript is shown, for that to be
  /// replaced, or with the chosen one if that model is not on the phone any more.
  private func transcribeAgain(_ open: OpenRecording) {
    let shown = open.recording.shownModel ?? open.keeper.versions(of: id).first?.model
    let model = shown.flatMap { models.available.contains($0) ? $0 : nil } ?? models.current
    open.keeper.transcribe(id, with: model)
  }
}

extension OpenRecording {
  /// What the bar says until the name has been scrolled away. An Entry has nothing to add.
  fileprivate var pageTitle: String { isSaved ? "" : "Unsaved" }

  /// That it is not saved, which has to stay in sight.
  fileprivate var warning: String? { isSaved ? nil : "Not saved" }

  /// What its page shows in place of a Transcript, or `nil` once it is finished.
  fileprivate var stage: TranscriptionStage? {
    switch recording.state {
    case .notStarted: .notStarted
    case .waiting: .waiting
    case .transcribing: .running(recording.progress)
    case .finished: nil
    case .failed, .cancelled, .interrupted:
      if let standing = recording.standing, let symbol = recording.state.symbol {
        .unfinished(standing, symbol: symbol)
      } else {
        nil
      }
    }
  }
}

/// Show what is known of a Recording as the heading of its page, whatever its
/// Transcription has come to.
private struct OpenHeading: View {
  let library: Library<SpeechModel>
  let open: OpenRecording

  /// What can be changed about it.
  let changes: RecordingHeading.Changes

  /// When the date was last worded, which decides what today is.
  @State private var now = Date.now

  var body: some View {
    RecordingHeading(
      name: open.recording.name, details: details, tags: open.recording.tags,
      changes: changes
    )
    .keepingToday($now)
  }

  /// When the Recording was added or arrived, how long it is, and its Folder if it is in one,
  /// or in violet that it is not saved.
  private var details: Text {
    let known = Text(
      open.recording.addedText(in: library.folderName(of: open.id), now: now))
    guard let warning = open.warning else { return known }
    let marked = Text(warning)
      .font(Theme.Style.detailWarning)
      .foregroundStyle(Theme.violet)
    return Text("\(known)\(detailSeparator)\(marked)")
  }
}

/// Save an Unsaved Recording to the Library, from the bar at the bottom of its page.
struct SaveButton: View {
  /// Whether there is only room for the first word of its name.
  let isShort: Bool

  let save: () -> Void

  var body: some View {
    Button(action: save) {
      BarButtonLabel(
        title: "Save to Library", symbol: "square.and.arrow.down",
        shortTitle: isShort ? "Save" : nil)
    }
    .buttonStyle(ProminentButtonStyle())
  }
}

/// Show the page of a finished Recording: its Transcript, which is read from disk once and
/// again when another is to be shown, below
/// what is known of the Recording, with its Summary a tap away, and a button that saves it if
/// it is not saved.
private struct SavedTranscript: View {
  let library: Library<SpeechModel>
  let player: Player
  let open: OpenRecording

  /// Where the audio of the Recording is.
  let audio: URL

  let openingWords: OpeningWords?

  /// Whether no other page lies above it.
  let isOnTop: Bool

  /// How many Recordings have arrived.
  let arrivalCount: Int

  /// Whether the Transcript opens at its top even while the Recording is playing.
  let opensAtTop: Bool

  let changes: RecordingHeading.Changes

  /// What Detect Speakers does, or `nil` if that is not offered.
  let detectSpeakers: (() -> Void)?

  let onSave: () -> Void

  @State private var transcript: Transcript?

  /// Who speaks in it, once that is known.
  @State private var labelling: Labelling?

  /// The lines as they are shown. They are kept, since this is looked at again whenever anything
  /// in the Library changes, and working them out takes a while for hours of speech.
  @State private var lines: [SpokenLine] = []

  /// Everybody who has a line once it is labelled, also while the labels are hidden.
  @State private var speakers: [ListedSpeaker] = []

  /// The same as they were detected, before any Merge.
  @State private var detectedSpeakers: [ListedSpeaker] = []

  @State private var isUnreadable = false

  /// Whether another Transcript has taken the place of the one that was
  /// opened, whose words and place mean nothing in it.
  @State private var hasSwitched = false

  @State private var isShowingSummary = false
  @State private var isShowingSpeakers = false

  /// Whether the Summary is closing for the list of Speakers to take its place.
  @State private var isNamingBeforeSummary = false

  /// What the person has written of the Recording for a Summary they did not ask for yet.
  @State private var summaryDescription = ""

  /// Whether the list of Speakers is out of the way, for the page to say something itself.
  @State private var isSpeakersSheetGone = true

  /// What was changed about the Speakers the last time, if that could not be saved.
  @State private var speakerFailure: SpeakerFailure?

  /// Whether the Summary was shown for the words that a search found in it.
  @State private var hasOpenedAtWords = false

  /// Of the page that stands in for a Transcript, which nothing scrolls but the person.
  @State private var position = ScrollPosition(idType: Int.self)

  var body: some View {
    Group {
      if let transcript {
        view(of: transcript)
          .sheet(isPresented: $isShowingSummary, onDismiss: leaveSummary) {
            SummarySheet(
              source: open, words: writtenWords, description: $summaryDescription,
              nameSpeakers: lines.hasUnnamedSpeaker ? { nameSpeakersBeforeSummary() } : nil
            ) {
              isShowingSummary = false
            }
          }
          .sheet(isPresented: $isShowingSpeakers, onDismiss: { isSpeakersSheetGone = true }) {
            if let labelling {
              SpeakersSheet(
                labelling: labelling, speakers: speakers, detected: detectedSpeakers,
                voiceSamples: VoiceSamplePlayer(
                  player: player, recording: open.playable, file: audio),
                failure: speakerFailure, changes: speakerChanges,
                anotherDetection: anotherDetection
              ) {
                isShowingSpeakers = false
              }
            }
          }
          // A name is saved on leaving its screen, and the sheet that would say so may be gone.
          .alert(
            speakerFailure?.title ?? "",
            isPresented: Binding {
              speakerFailure != nil && isSpeakersSheetGone
            } set: { isPresented in
              if !isPresented { speakerFailure = nil }
            },
            presenting: speakerFailure
          ) { _ in
            Button("OK") {}
          } message: { failure in
            Text(failure.text)
          }
          .onAppear {
            // Once, and not again on coming back from what was opened above this page.
            guard writtenWords != nil, !hasOpenedAtWords else { return }
            hasOpenedAtWords = true
            isShowingSummary = isOnTop
          }
      } else {
        ReadingPage(
          name: open.recording.name, pageTitle: open.pageTitle, subtitle: open.warning ?? "",
          player: PlayerView(player: player, recording: open.playable, file: audio),
          leaveText: {}, position: $position
        ) {
          heading
        } underHeading: {
          EmptyView()
        } content: {
          if isUnreadable {
            EmptyPage(
              title: "The saved transcript couldn't be read",
              symbol: "exclamationmark.triangle",
              advice: open.isSaved
                ? "The recording itself is still in the Library."
                : "The recording itself is still there, and can be played.",
              symbolColor: Theme.warning)
          }
        }
        .toolbar {
          if isUnreadable, open.canBeSaved {
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { SaveButton(isShort: false, save: onSave) }
            ToolbarSpacer(.flexible, placement: .bottomBar)
          }
        }
      }
    }
    .onChange(of: isOnTop) {
      if !isOnTop { closeSheets() }
    }
    .onChange(of: arrivalCount) { closeSheets() }
    .onAppear {
      guard transcript == nil else { return }
      readTranscript()
    }
    .onChange(of: shown) { old, new in
      hasSwitched = true
      readTranscript()
      // Nothing else tells VoiceOver, which is somewhere in the text.
      if new.count != old.count {
        AccessibilityNotification.Announcement("The new transcript is ready").post()
      }
    }
    .onChange(of: open.recording.speakers) { _, speakers in
      // The person reads on undisturbed until it is over. By then it may be another text, if this
      // one was from before the times of words were kept.
      if speakers?.isUnderway != true { readTranscript() }
      // Nothing else tells VoiceOver, which is somewhere in the text.
      if speakers == .done {
        AccessibilityNotification.Announcement("Speakers detected").post()
      } else if let speakers, let standing = speakers.standing, speakers != .detecting {
        AccessibilityNotification.Announcement(standing.spokenText()).post()
      }
    }
    .onChange(of: open.recording.options.includesSpeakers) { writeLines() }
  }

  /// What tells the Transcript that is shown from any other: the model that made it, and how often
  /// another was made.
  private struct Shown: Hashable {
    let model: ModelID?
    let count: Int
  }

  private var shown: Shown {
    Shown(model: open.recording.shownModel, count: open.recording.anotherTranscriptCount)
  }

  /// Read the Transcript that is to be shown with who speaks in it, keeping the one that is shown
  /// if there is none.
  private func readTranscript() {
    transcript = open.keeper.transcript(of: open.id) ?? transcript
    isUnreadable = transcript == nil
    labelling = open.keeper.labelling(of: open.id)
    if labelling == nil { isShowingSpeakers = false }
    writeLines()
  }

  /// Work out the lines, without their Speakers if those are hidden, and who the Speakers are.
  private func writeLines() {
    let labelled = labelling.flatMap { transcript?.lines(labelledBy: $0) }
    speakers = labelling.flatMap { transcript?.speakers(labelledBy: $0) } ?? []
    detectedSpeakers = speakers
    if let labelling, !labelling.merges.isEmpty {
      detectedSpeakers = transcript?.speakers(labelledBy: labelling.separated) ?? []
    }
    let shown = open.recording.options.includesSpeakers ? labelled : nil
    lines = shown ?? transcript?.lines() ?? []
  }

  private func closeSheets() {
    isNamingBeforeSummary = false
    isShowingSummary = false
    isShowingSpeakers = false
  }

  /// Close the question about the Summary, for the Speakers to be named. Nothing is asked for: the
  /// person opens the Summary again once they are done.
  private func nameSpeakersBeforeSummary() {
    isNamingBeforeSummary = true
    isShowingSummary = false
  }

  /// Show the Speakers if the Summary was closed for that, which has to be gone first.
  private func leaveSummary() {
    if isNamingBeforeSummary {
      isNamingBeforeSummary = false
      showSpeakers()
    } else {
      summaryDescription = ""
    }
  }

  private func showSpeakers() {
    speakerFailure = nil
    isSpeakersSheetGone = false
    isShowingSpeakers = true
  }

  /// What the list of Speakers does, on every line at once.
  private var speakerChanges: SpeakerChanges {
    SpeakerChanges(
      name: { voice, typed, labelling in
        // They left it as it is, which is no reason to read and write it.
        if let current = self.labelling, typed == current.name(of: voice) ?? "" {
          speakerFailure = nil
          return current
        }
        return change(orFail: .name) {
          try open.keeper.nameSpeaker(voice, as: typed, in: labelling, of: open.id)
        }
      },
      merge: { one, other, labelling in
        change(orFail: .merge) {
          try open.keeper.mergeSpeakers(one, other, in: labelling, of: open.id)
        }
      },
      separate: { voice, labelling in
        change(orFail: .separation) {
          try open.keeper.separateSpeaker(voice, in: labelling, of: open.id)
        }
      },
      limit: { limit, labelling in
        change(orFail: .limit) {
          try open.keeper.limitSpeakers(to: limit, in: labelling, of: open.id)
        }
      })
  }

  /// What the list of Speakers asks for where their number can't be changed at once. A Recording
  /// that isn't saved has none, since its Speakers can't be detected later.
  private var anotherDetection: AnotherDetection? {
    open.entry.map { entry in
      AnotherDetection(
        speakers: entry.speakers, progress: entry.progress, limit: entry.options.speakerLimit,
        detect: entry.canDetectSpeakersAgain
          ? { library.detectSpeakersAgain(of: entry.id, atMost: $0) } : nil)
    }
  }

  /// Show the lines as they are after `change`, and return the Labelling there is now. It is `nil`
  /// if the change could not be saved, which the person is told as `failure`.
  private func change(
    orFail failure: SpeakerFailure, _ change: () throws -> Labelling?
  ) -> Labelling? {
    do {
      let changed = try change()
      speakerFailure = nil
      if let changed, changed != labelling {
        labelling = changed
        writeLines()
      }
      // Without a change, Speakers were detected again since, which is no failure.
      return changed ?? labelling
    } catch {
      speakerFailure = failure
      AccessibilityNotification.Announcement(failure.text).post()
      return nil
    }
  }

  /// What stays in sight in the bar: how far the Speaker Detection is, or that it is waiting, or
  /// else that the Recording is not saved.
  private var subtitle: String {
    if let speakers = open.recording.speakers, speakers.isUnderway,
      let standing = speakers.standing
    {
      return speakers == .waiting
        ? standing.title : "\(standing.title) \(open.recording.progressText)"
    }
    return open.warning ?? ""
  }

  /// The words to search the Transcript for from the start, if any.
  private var spokenWords: String? {
    if case .spoken(let words) = openingWords { words } else { nil }
  }

  /// The words to show the Summary for from the start, if any.
  private var writtenWords: SearchWords? {
    if case .written(let words) = openingWords { SearchWords(words) } else { nil }
  }

  /// Show the `transcript` with what can be done beside Copy and Share.
  ///
  /// It is one view whether or not the Recording is saved, for the person to stay where they
  /// are in the text.
  private func view(of transcript: Transcript) -> some View {
    let offersSummary = !transcript.segments.isEmpty
    let options = open.recording.options
    return TranscriptView(
      name: open.recording.name, pageTitle: open.pageTitle, subtitle: subtitle,
      lines: lines, player: player, recording: open.playable, file: audio,
      includesTimestamps: options.includesTimestamps,
      includesSpeakers: labelling == nil ? nil : options.includesSpeakers,
      speakerCredit: options.includesSpeakers ? labelling?.models.credit : nil,
      openingWords: hasSwitched ? nil : spokenWords, opensAtTop: opensAtTop && !hasSwitched,
      includeTimestamps: { open.keeper.includeTimestamps($0, in: open.id) },
      includeSpeakers: { open.keeper.includeSpeakers($0, in: open.id) },
      nameSpeakers: speakers.isEmpty ? nil : { showSpeakers() },
      hasActions: offersSummary || open.canBeSaved
    ) {
      heading
    } underHeading: {
      TranscriptVersions(recording: open.recording, keeper: open.keeper)
      // Where it was never asked for, only the menu offers it, for a memo not to be told that it
      // lacks something.
      if let speakers = open.recording.speakers, speakers.standing != nil || detectSpeakers != nil {
        SpeakerStanding(
          speakers: speakers, progress: open.recording.progress,
          cancel: { open.keeper.cancel(open.id) }, detect: detectSpeakers)
      }
      if !speakers.isEmpty {
        // Here and not in the bars, which are full.
        Button(action: showSpeakers) {
          Label("Speakers", systemImage: "person.2")
        }
        .font(Theme.Style.detail)
        .buttonStyle(.borderless)
        .frame(minHeight: Theme.Distance.touchTarget)
        // There is room enough in what can be tapped, here and in the player above.
        .padding(.top, -Theme.Distance.segments)
      }
    } actions: {
      if open.canBeSaved {
        // Beside the button for the Summary, all of it would push Share out of the bar.
        SaveButton(isShort: offersSummary, save: onSave)
      }
      if offersSummary {
        Button {
          isShowingSummary = true
        } label: {
          if open.isSaved {
            BarButtonLabel(title: "Summary", symbol: "list.bullet.clipboard")
          } else {
            // A symbol alone, as Copy and Share are here, for want of room.
            Label("Summary", systemImage: "list.bullet.clipboard")
              .labelStyle(.iconOnly)
          }
        }
        .disabled(!open.recording.canBeSummarized)
      }
    }
    // Its lines, a search and what was heard are of the text it was opened with.
    .id(shown)
  }

  private var heading: some View {
    OpenHeading(library: library, open: open, changes: changes)
  }
}
