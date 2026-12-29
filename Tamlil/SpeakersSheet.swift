import SwiftUI
import TamlilCore

/// What the person changed about the Speakers, and could not be saved.
enum SpeakerFailure {
  case name
  case merge
  case separation
  case limit

  /// What the person is told.
  var text: String {
    let change =
      switch self {
      case .name: "The name wasn't saved."
      case .merge: "The speakers weren't merged."
      case .separation: "The speaker wasn't separated."
      case .limit: "The number of speakers wasn't changed."
      }
    return "\(change) Check that there is enough free space."
  }

  /// The same as the title of an alert.
  var title: String {
    switch self {
    case .name: "Name Not Saved"
    case .merge: "Speakers Not Merged"
    case .separation: "Speaker Not Separated"
    case .limit: "Number of Speakers Not Changed"
    }
  }
}

/// What the person can say of the Speakers. Each is told the Labelling that they are of, and
/// returns the one that is shown then, or `nil` if the change could not be saved. That is another
/// one, with nothing changed, if Speakers were detected again meanwhile.
struct SpeakerChanges {
  /// Give the Speaker who is this voice the name that was typed.
  let name: (Int, String, Labelling) -> Labelling?

  /// Take the two for the same person.
  let merge: (Speaker, Speaker, Labelling) -> Labelling?

  /// Take this voice out of its Merge.
  let separate: (Int, Labelling) -> Labelling?

  /// Have this many Speakers at most, or as many as Automatic found if it is `nil`.
  let limit: (Int?, Labelling) -> Labelling?
}

/// Detect the Speakers of an Entry again for another number of them, where that can't be changed
/// at once because Tamlil did not keep what each voice sounds like.
struct AnotherDetection {
  /// Where the last Speaker Detection stands.
  let speakers: SpeakerState?

  /// How much of it is done, from 0 to 1, while it is running.
  let progress: Double

  /// The number that was asked for with it, if any.
  let limit: Int?

  /// Ask for this many Speakers at most, or `nil` while that has to wait for something else.
  let detect: ((Int) -> Void)?

  /// Whether it is waiting or running.
  var isUnderway: Bool { speakers?.isUnderway == true }

  /// Why the number can't be chosen now, or `nil` if it can be.
  var obstacle: String? {
    if let speakers, isUnderway, let standing = speakers.standing {
      let title =
        speakers == .waiting ? standing.title : "\(standing.title) \(percentageText(progress))"
      return "\(title). The speakers below stay until that is done."
    }
    return detect == nil
      ? "You can choose it once the recording has been transcribed again." : nil
  }

  /// That the last one did not come about, if so.
  var failure: String? { isUnderway ? nil : speakers?.standing.map { "\($0.title)." } }
}

/// Play the Voice Samples of one Recording.
struct VoiceSamplePlayer {
  let player: Player
  let recording: PlayableRecording

  /// Where the audio of the Recording is.
  let file: URL

  /// Whether the Recording could not be played when the person last tried.
  @MainActor var hasFailed: Bool { player.hasFailed(recording) }

  @MainActor func isPlaying(_ sample: VoiceSample) -> Bool {
    player.isPlaying(sample, of: recording)
  }

  @MainActor func play(_ sample: VoiceSample) { player.play(sample, of: recording, in: file) }

  /// Stop the one that is playing, if any.
  @MainActor func stop() { player.stopVoiceSample() }
}

/// List the Speakers of a Transcript, each with something they said, which can be played, and let
/// the person open one to give them a name, or to say that another is the same person. Above them
/// is how many there are at most, where that can be chosen.
struct SpeakersSheet: View {
  /// What was heard, with the names and the Merges made so far.
  let labelling: Labelling

  /// Those of them who have a line, by their numbers.
  let speakers: [ListedSpeaker]

  /// The same as they were detected, before any Merge.
  let detected: [ListedSpeaker]

  let voiceSamples: VoiceSamplePlayer

  /// What could not be saved the last time, if anything.
  let failure: SpeakerFailure?

  let changes: SpeakerChanges

  /// What choosing a number comes to where it can't apply at once, or `nil` if it isn't offered
  /// there.
  let anotherDetection: AnotherDetection?

  /// Called when the person is done.
  let close: () -> Void

  /// The number that was chosen, while the person is asked whether to detect the Speakers again.
  @State private var askedLimit: Int?

  /// The voice of the Speaker whose screen is open, if any.
  @State private var path: [Int] = []

  /// How high the sheet is, and how high it was before the screen of a Speaker was opened.
  @State private var detent = PresentationDetent.medium
  @State private var listDetent = PresentationDetent.medium

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NavigationStack(path: $path) {
      list
        .navigationDestination(for: Int.self) { voice in
          SpeakerScreen(
            voice: voice, labelling: labelling, speakers: speakers, detected: detected,
            voiceSamples: voiceSamples, failure: failure, changes: changes, close: close)
        }
    }
    .alert(
      "Detect Speakers Again?",
      isPresented: Binding {
        askedLimit != nil
      } set: { isPresented in
        if !isPresented { askedLimit = nil }
      },
      presenting: askedLimit
    ) { limit in
      Button("Detect Again") { anotherDetection?.detect?(limit) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text(detectionReason)
    }
    .presentationDetents(
      typeSize.isAccessibilitySize ? [.large] : [.medium, .large],
      selection: Binding {
        typeSize.isAccessibilitySize ? .large : detent
      } set: {
        detent = $0
      })
    .onChange(of: labelling) { old, new in
      let isSame = new.isSameDetection(as: old)
      // The same voice may be somebody else by now.
      if !isSame { path = [] }
      // What is playing may not be shown any more, with the button that stops it.
      if !isSame || new.merges != old.merges { voiceSamples.stop() }
      // The rows below change, which nothing else tells VoiceOver.
      if new.speakerLimit != old.speakerLimit {
        AccessibilityNotification.Announcement(
          fewerText ?? speakerCountText(detected.count)
        ).post()
      }
    }
    .onChange(of: path) { old, new in
      // Half a screen has no room for all that there is to do with a Speaker.
      if old.isEmpty, !new.isEmpty {
        listDetent = detent
        detent = .large
      } else if new.isEmpty {
        detent = listDetent
      }
      // Going back leaves behind what the screen of a Speaker plays.
      if new.count < old.count { voiceSamples.stop() }
    }
    .onDisappear { voiceSamples.stop() }
  }

  /// That fewer Speakers were heard than the person said there are, if so.
  private var fewerText: String? {
    fewerSpeakersText(detected.count, limit: labelling.speakerLimit)
  }

  /// Why the Speakers have to be detected again for another number, and what that comes to.
  private var detectionReason: String {
    let reason =
      "These speakers were detected before Tamlil kept what each voice sounds like, so it has to "
      + "listen to the recording again, which takes a while. The speakers you have stay until "
      + "then."
    // Nothing brings those back, unlike after every later change of the number.
    return labelling.merges.isEmpty
      ? reason : "\(reason) After that, the ones you merged are separate again."
  }

  /// The number that is shown. While the person is asked about one it is that, and Automatic again
  /// if they say no.
  private var shownLimit: Int? {
    guard !labelling.canLimitSpeakers, let anotherDetection else { return labelling.speakerLimit }
    return askedLimit ?? (anotherDetection.isUnderway ? anotherDetection.limit : nil)
  }

  /// Offer the number of Speakers, which applies at once or, where it can't, once the person has
  /// agreed to have them detected again.
  private var limitSection: some View {
    Section {
      let title = "Number of Speakers"
      let picker = Picker(
        selection: Binding {
          shownLimit
        } set: { limit in
          if labelling.canLimitSpeakers {
            _ = changes.limit(limit, labelling)
          } else {
            askedLimit = limit
          }
        }
      ) {
        Text("Automatic").tag(Int?.none)
        ForEach(Labelling.speakerLimits, id: \.self) { limit in
          Text("\(limit)").tag(Int?.some(limit))
        }
      } label: {
        Text(title)
          .foregroundStyle(Theme.ink)
      }
      .pickerStyle(.menu)
      .tint(Theme.blue)
      .disabled(limitObstacle != nil)
      if typeSize.isAccessibilitySize {
        // The number goes below, since beside it the words would be broken in two.
        VStack(alignment: .leading, spacing: Theme.Distance.close) {
          Text(title)
            .foregroundStyle(Theme.ink)
            .accessibilityHidden(true)
          picker
            .labelsHidden()
        }
      } else {
        picker
      }
    } footer: {
      if failure == .limit {
        Text(SpeakerFailure.limit.text)
          .foregroundStyle(Theme.warning)
      } else if let limitObstacle {
        Text(limitObstacle)
          .foregroundStyle(Theme.ink2)
      } else if !labelling.canLimitSpeakers, let failure = anotherDetection?.failure {
        Text(failure)
          .foregroundStyle(Theme.warning)
      } else if let fewerText {
        Text(fewerText)
          .foregroundStyle(Theme.ink2)
      }
    }
    .sheetCells()
  }

  /// Why the number can't be chosen now, if so.
  private var limitObstacle: String? {
    labelling.canLimitSpeakers ? nil : anotherDetection?.obstacle
  }

  private var list: some View {
    List {
      if labelling.canLimitSpeakers || anotherDetection != nil { limitSection }
      Section {
        ForEach(speakers) { listed in
          HStack(spacing: Theme.Distance.close) {
            // Beside the link and not in it, for each to be tapped and read out on its own.
            FirstVoiceSampleButton(listed: listed, voiceSamples: voiceSamples)
            NavigationLink(value: listed.id) { SpeakerRow(listed: listed) }
          }
        }
      } header: {
        // Above the list and not below, where a long one would hide it.
        if let failure, failure != .limit {
          Text(failure.text)
            .foregroundStyle(Theme.warning)
            .textCase(nil)
        } else if voiceSamples.hasFailed {
          PlaybackFailureText()
            .textCase(nil)
        } else {
          Text("Tap a speaker to name or merge them.")
            .font(Theme.Style.small)
            .foregroundStyle(Theme.ink2)
            .textCase(nil)
        }
      }
      .sheetCells()
    }
    // Less than the system's, for half a screen to show the first few.
    .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
    .sheetBackground()
    .noticesAtTop(isOnRaised: true)
    .navigationTitle("Speakers")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
    }
  }
}

/// Show one Speaker in the list: what they are called, their number beside a name, since two may
/// have the same one, and something they said.
private struct SpeakerRow: View {
  let listed: ListedSpeaker

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let speaker = listed.speaker
    let layout = typeSize.sideBySide(
      alignment: .firstTextBaseline, spacing: Theme.Distance.close)
    VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
      layout {
        Text(speaker.label)
          .font(Theme.Style.entryName)
          .foregroundStyle(Theme.ink)
        if speaker.name != nil {
          Text(speaker.numberLabel)
            .font(Theme.Style.small)
            .foregroundStyle(Theme.ink2)
            // A long name wraps instead.
            .fixedSize()
        }
      }
      SpokenSample(text: listed.sample)
        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
    }
    // Otherwise the line below the row may start at the other side, where the Hebrew does.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    .accessibilityElement(children: .combine)
  }
}

/// Show one Speaker, with the field for their name on top, and below it their Voice Samples, who is
/// merged with them and who else may be the same person.
///
/// The name is saved when the person is done typing or leaves the screen, whichever way. After a
/// Merge the screen stays, for the next one, and is that of the merged Speaker.
private struct SpeakerScreen: View {
  /// What was heard, as it is now.
  let labelling: Labelling

  let speakers: [ListedSpeaker]
  let detected: [ListedSpeaker]
  let voiceSamples: VoiceSamplePlayer
  let failure: SpeakerFailure?
  let changes: SpeakerChanges
  let close: () -> Void

  /// The Speaker whose screen it is, who may be another one after a Merge.
  @State private var voice: Int

  @State private var typed: String

  /// What was heard when the screen was opened. What is said here is of the Speakers of that, also
  /// if Speakers are detected again meanwhile.
  @State private var openedLabelling: Labelling

  /// Whether the others are shown, to choose who is the same person.
  @State private var isChoosing = false

  @Environment(\.dynamicTypeSize) private var typeSize

  init(
    voice: Int, labelling: Labelling, speakers: [ListedSpeaker], detected: [ListedSpeaker],
    voiceSamples: VoiceSamplePlayer, failure: SpeakerFailure?, changes: SpeakerChanges,
    close: @escaping () -> Void
  ) {
    self.labelling = labelling
    self.speakers = speakers
    self.detected = detected
    self.voiceSamples = voiceSamples
    self.failure = failure
    self.changes = changes
    self.close = close
    _voice = State(initialValue: voice)
    _typed = State(initialValue: labelling.name(of: voice) ?? "")
    _openedLabelling = State(initialValue: labelling)
  }

  var body: some View {
    let voices = labelling.voices(of: voice)
    // One whose every word is cross talk since a Merge of others has no line for now.
    if let listed = speakers.first(where: { voices.contains($0.id) })
      ?? detected.first(where: { $0.id == voice })
    {
      page(
        of: listed,
        merged: detected.filter { voices.contains($0.id) && $0.id != listed.id },
        others: speakers.filter { !voices.contains($0.id) })
    }
  }

  /// Show the Speaker `listed` with those who are `merged` with them, and the `others`.
  private func page(
    of listed: ListedSpeaker, merged: [ListedSpeaker], others: [ListedSpeaker]
  ) -> some View {
    let speaker = listed.speaker
    return List {
      Section {
        TextField("Name", text: $typed, prompt: Text("Name").foregroundStyle(Theme.ink2))
          .foregroundStyle(Theme.ink)
          .autocorrectionDisabled()
          .textInputAutocapitalization(.words)
          .submitLabel(.done)
          .onSubmit { _ = save() }
      } footer: {
        if let failure, failure == .name {
          Text(failure.text)
            .foregroundStyle(Theme.warning)
        } else {
          Text(
            "It takes the place of \(quoted(speaker.numberLabel)) on every line. Leave it empty to "
              + "go by the number."
          )
          .foregroundStyle(Theme.ink2)
        }
      }
      .sheetCells()
      Section {
        ForEach(Array(listed.voiceSamples.enumerated()), id: \.element) { index, sample in
          HStack(spacing: Theme.Distance.close) {
            VoiceSampleButton(
              title: "Play Voice Sample \(index + 1)", sample: sample, voiceSamples: voiceSamples)
            SpokenSample(text: sample.text)
          }
          .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
      } header: {
        if voiceSamples.hasFailed {
          PlaybackFailureText()
            .textCase(nil)
        } else {
          Text("Voice samples")
            .foregroundStyle(Theme.ink2)
            .textCase(nil)
        }
      }
      .sheetCells()
      if !merged.isEmpty { mergedSection(of: speaker, with: merged) }
      if !others.isEmpty { othersSection(for: speaker, offering: others) }
    }
    .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
    // Scrolling to a Voice Sample is no reason to stop typing.
    .scrollDismissesKeyboard(.interactively)
    .sheetBackground()
    .noticesAtTop(isOnRaised: true)
    .navigationTitle(speaker.label)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Done") {
          if save() { close() }
        }
      }
    }
    .onChange(of: speaker.name) { _, name in
      // As it was saved, without spaces around it.
      typed = name ?? ""
    }
    .onDisappear { _ = save() }
  }

  /// List those who are `merged` with `speaker`, each with a button that takes them out.
  private func mergedSection(of speaker: Speaker, with merged: [ListedSpeaker]) -> some View {
    Section {
      ForEach(merged) { part in
        let layout = typeSize.sideBySide(spacing: Theme.Distance.close)
        layout {
          HStack(spacing: Theme.Distance.close) {
            FirstVoiceSampleButton(listed: part, voiceSamples: voiceSamples)
            SpeakerRow(listed: part)
          }
          Button("Separate") { separate(part.speaker) }
            .buttonStyle(.borderless)
            .fixedSize()
            .frame(minHeight: Theme.Distance.touchTarget)
            .accessibilityLabel("Separate \(isolated(part.speaker.label))")
        }
      }
    } header: {
      sectionHeader("Also detected as", failing: .separation)
    }
    .sheetCells()
  }

  /// Offer the `others`, one of whom may be the same person as `speaker`.
  private func othersSection(
    for speaker: Speaker, offering others: [ListedSpeaker]
  ) -> some View {
    Section {
      // It stays open after a Merge, since one person is often heard as several.
      DisclosureGroup(isExpanded: $isChoosing) {
        ForEach(others) { other in
          HStack(spacing: Theme.Distance.close) {
            FirstVoiceSampleButton(listed: other, voiceSamples: voiceSamples)
            Button {
              merge(speaker, with: other.speaker)
            } label: {
              SpeakerRow(listed: other)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Merges the two speakers.")
          }
        }
      } label: {
        Text("Same person as…")
          .foregroundStyle(Theme.ink)
      }
    } header: {
      if failure == .merge { sectionHeader("", failing: .merge) }
    }
    .sheetCells()
  }

  /// Head a section with `title`, or with what could not be saved if that is `failing`.
  @ViewBuilder private func sectionHeader(
    _ title: String, failing: SpeakerFailure
  ) -> some View {
    if failure == failing {
      Text(failing.text)
        .foregroundStyle(Theme.warning)
        .textCase(nil)
    } else {
      Text(title)
        .foregroundStyle(Theme.ink2)
        .textCase(nil)
    }
  }

  /// Save the name as it is typed, and return false if that could not be done.
  private func save() -> Bool { changes.name(voice, typed, openedLabelling) != nil }

  /// Take `speaker`, whose screen this is, and `other` for the same person, and go on as the
  /// screen of the two.
  private func merge(_ speaker: Speaker, with other: Speaker) {
    // What is typed is the name of the one it was typed for, whoever keeps theirs.
    guard save(), let merged = changes.merge(speaker, other, openedLabelling),
      merged.isSameDetection(as: openedLabelling)
    else { return }
    voice = speaker.number < other.number ? speaker.voice : other.voice
    // Or the name of before would be given to both on leaving.
    typed = merged.name(of: voice) ?? ""
    AccessibilityNotification.Announcement("Speakers merged").post()
  }

  /// Take `part` out of the Merge, and stay with the others.
  private func separate(_ part: Speaker) {
    guard save(), let separated = changes.separate(part.voice, openedLabelling),
      separated.isSameDetection(as: openedLabelling)
    else { return }
    typed = separated.name(of: voice) ?? ""
    AccessibilityNotification.Announcement("Speaker separated").post()
  }
}

/// Play the first Voice Sample of a Speaker, whose text their row shows.
private struct FirstVoiceSampleButton: View {
  let listed: ListedSpeaker
  let voiceSamples: VoiceSamplePlayer

  var body: some View {
    if let sample = listed.voiceSamples.first {
      VoiceSampleButton(
        title: "Play \(isolated(listed.speaker.label))", sample: sample,
        voiceSamples: voiceSamples)
    }
  }
}

/// Offer to play one Voice Sample or, while it is playing, to stop it.
private struct VoiceSampleButton: View {
  /// What playing it is called, for VoiceOver.
  let title: String

  let sample: VoiceSample
  let voiceSamples: VoiceSamplePlayer

  var body: some View {
    let isPlaying = voiceSamples.isPlaying(sample)
    ZStack {
      // As wide as the wider of the two, or in large text what is beside it would move.
      ForEach(["play.fill", "stop.fill"], id: \.self) { Image(systemName: $0) }
        .font(Theme.Style.playerSymbol)
        .hidden()
      PlayerButton(
        title: isPlaying ? "Stop" : title, systemImage: isPlaying ? "stop.fill" : "play.fill"
      ) {
        if isPlaying { voiceSamples.stop() } else { voiceSamples.play(sample) }
      }
      // Keeps VoiceOver from talking over the beginning.
      .accessibilityAddTraits(isPlaying ? [] : .startsMediaSession)
    }
  }
}

/// Set something a Speaker said, as it is in the Transcript.
private struct SpokenSample: View {
  let text: String

  var body: some View {
    Text(text)
      .font(Theme.Style.foundLine)
      .lineSpacing(Theme.Distance.foundLines)
      .foregroundStyle(Theme.ink)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      // It is Hebrew, so it starts at the right edge whatever the language of the phone.
      .environment(\.layoutDirection, .rightToLeft)
  }
}
