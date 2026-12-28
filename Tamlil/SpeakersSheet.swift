import SwiftUI
import TamlilCore

/// List the Speakers of a Transcript, each with something they said, and let the person open one
/// to give them a name.
struct SpeakersSheet: View {
  static let failureText = "The name wasn't saved. Check that there is enough free space."

  /// What was heard, with the names given so far.
  let labelling: Labelling

  /// Those of them who have a line, by their numbers.
  let speakers: [ListedSpeaker]

  /// Whether the last name could not be saved.
  let hasFailed: Bool

  /// Called with the voice of a Speaker, what was typed for them, and the Labelling that the voice
  /// is of. It returns false if the name could not be saved.
  let name: (Int, String, Labelling) -> Bool

  /// Called when the person is done.
  let close: () -> Void

  /// The voice of the Speaker whose screen is open, if any.
  @State private var path: [Int] = []

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NavigationStack(path: $path) {
      list
        .navigationDestination(for: Int.self) { voice in
          if let listed = speakers.first(where: { $0.id == voice }) {
            SpeakerScreen(
              listed: listed, labelling: labelling, hasFailed: hasFailed, name: name, close: close)
          }
        }
    }
    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    .onChange(of: labelling) { old, new in
      // The same voice may be somebody else by now.
      if !new.isSameDetection(as: old) { path = [] }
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
        if hasFailed {
          Text(Self.failureText)
            .foregroundStyle(Theme.warning)
            .textCase(nil)
        } else {
          Text("Tap a speaker to give them a name.")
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

/// Show one Speaker, with the field for their name on top.
///
/// The name is saved when the person is done typing or leaves the screen, whichever way.
private struct SpeakerScreen: View {
  let listed: ListedSpeaker
  let hasFailed: Bool
  let name: (Int, String, Labelling) -> Bool
  let close: () -> Void

  @State private var typed: String

  /// What was heard when the screen was opened. What is typed is for the Speaker of that, also if
  /// Speakers are detected again meanwhile.
  @State private var labelling: Labelling

  init(
    listed: ListedSpeaker, labelling: Labelling, hasFailed: Bool,
    name: @escaping (Int, String, Labelling) -> Bool, close: @escaping () -> Void
  ) {
    self.listed = listed
    self.hasFailed = hasFailed
    self.name = name
    self.close = close
    _typed = State(initialValue: listed.speaker.name ?? "")
    _labelling = State(initialValue: labelling)
  }

  var body: some View {
    let speaker = listed.speaker
    List {
      Section {
        TextField("Name", text: $typed, prompt: Text("Name").foregroundStyle(Theme.ink2))
          .foregroundStyle(Theme.ink)
          .autocorrectionDisabled()
          .textInputAutocapitalization(.words)
          .submitLabel(.done)
          .onSubmit { _ = save() }
      } footer: {
        if hasFailed {
          Text(SpeakersSheet.failureText)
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

  /// Save the name as it is typed, and return false if that could not be done.
  private func save() -> Bool { name(listed.id, typed, labelling) }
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
