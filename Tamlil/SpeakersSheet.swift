import SwiftUI
import TamlilCore

/// What the person changed about a Speaker, and could not be saved.
enum SpeakerFailure {
  case name
  case merge
  case separation

  /// What the person is told.
  var text: String {
    let change =
      switch self {
      case .name: "The name wasn't saved."
      case .merge: "The speakers weren't merged."
      case .separation: "The speaker wasn't separated."
      }
    return "\(change) Check that there is enough free space."
  }

  /// The same as the title of an alert.
  var title: String {
    switch self {
    case .name: "Name Not Saved"
    case .merge: "Speakers Not Merged"
    case .separation: "Speaker Not Separated"
    }
  }
}

/// What the person can say of a Speaker. Each is told the Labelling that the Speaker is of, and
/// returns the one that is shown then, or `nil` if the change could not be saved. That is another
/// one, with nothing changed, if Speakers were detected again meanwhile.
struct SpeakerChanges {
  /// Give the Speaker who is this voice the name that was typed.
  let name: (Int, String, Labelling) -> Labelling?

  /// Take the two for the same person.
  let merge: (Speaker, Speaker, Labelling) -> Labelling?

  /// Take this voice out of its Merge.
  let separate: (Int, Labelling) -> Labelling?
}

/// List the Speakers of a Transcript, each with something they said, and let the person open one
/// to give them a name, or to say that another is the same person.
struct SpeakersSheet: View {
  /// What was heard, with the names and the Merges made so far.
  let labelling: Labelling

  /// Those of them who have a line, by their numbers.
  let speakers: [ListedSpeaker]

  /// The same as they were detected, before any Merge.
  let detected: [ListedSpeaker]

  /// What could not be saved the last time, if anything.
  let failure: SpeakerFailure?

  let changes: SpeakerChanges

  /// Called when the person is done.
  let close: () -> Void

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
            failure: failure, changes: changes, close: close)
        }
    }
    .presentationDetents(
      typeSize.isAccessibilitySize ? [.large] : [.medium, .large],
      selection: Binding {
        typeSize.isAccessibilitySize ? .large : detent
      } set: {
        detent = $0
      })
    .onChange(of: labelling) { old, new in
      // The same voice may be somebody else by now.
      if !new.isSameDetection(as: old) { path = [] }
    }
    .onChange(of: path) { old, new in
      // Half a screen has no room for all that there is to do with a Speaker.
      if old.isEmpty, !new.isEmpty {
        listDetent = detent
        detent = .large
      } else if new.isEmpty {
        detent = listDetent
      }
    }
  }

  private var list: some View {
    List {
      Section {
        ForEach(speakers) { listed in
          NavigationLink(value: listed.id) { SpeakerRow(listed: listed) }
        }
      } header: {
        // Above the list and not below, where a long one would hide it.
        if let failure {
          Text(failure.text)
            .foregroundStyle(Theme.warning)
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

/// Show one Speaker, with the field for their name on top, and below it who is merged with them and
/// who else may be the same person.
///
/// The name is saved when the person is done typing or leaves the screen, whichever way. After a
/// Merge the screen stays, for the next one, and is that of the merged Speaker.
private struct SpeakerScreen: View {
  /// What was heard, as it is now.
  let labelling: Labelling

  let speakers: [ListedSpeaker]
  let detected: [ListedSpeaker]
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
    failure: SpeakerFailure?, changes: SpeakerChanges, close: @escaping () -> Void
  ) {
    self.labelling = labelling
    self.speakers = speakers
    self.detected = detected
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
        SpokenSample(text: listed.sample)
      } header: {
        Text("What they said")
          .foregroundStyle(Theme.ink2)
          .textCase(nil)
      }
      .sheetCells()
      if !merged.isEmpty { mergedSection(of: speaker, with: merged) }
      if !others.isEmpty { othersSection(for: speaker, offering: others) }
    }
    .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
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
          SpeakerRow(listed: part)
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
          Button {
            merge(speaker, with: other.speaker)
          } label: {
            SpeakerRow(listed: other)
              .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityHint("Merges the two speakers.")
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
