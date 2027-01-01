import SwiftUI
import TamlilCore
import TamlilEngine

/// Lay out a sheet that asks for something before a Recording is transcribed, or its Speakers are
/// detected: the `rows` of a form, and below them the one button that goes on.
struct OptionsSheet<Rows: View>: View {
  let title: String

  /// What the button that backs out is called.
  let cancelTitle: String

  let cancel: () -> Void

  /// What the main button is called, and what it does.
  let mainTitle: String
  let main: () -> Void

  /// How high it is at first, unless the text is very large. Half a screen has no room for the
  /// rows of a Transcription.
  var detent = PresentationDetent.fraction(0.66)

  /// The sections of the form.
  @ViewBuilder let rows: Rows

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NavigationStack {
      Form { rows }
        // Less than the system's, for the smaller sheet to show all there is to say.
        .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
        .sheetBackground()
        .noticesAtTop(isOnRaised: true)
        .safeAreaInset(edge: .bottom) {
          WideButton(title: mainTitle, action: main)
            .padding(Theme.Distance.inset)
            .background(Theme.raised)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(cancelTitle, action: cancel) }
        }
    }
    // Very large text needs all the room there is between the bar and the button.
    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [detent, .large])
  }
}

/// Name the Recording that such a sheet is about, with what is known of it below.
struct SheetRecordingRow: View {
  let name: String

  /// It is empty if nothing is known.
  let details: String

  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
        Text(name)
          .font(Theme.Style.entryName)
          .foregroundStyle(Theme.ink)
        if !details.isEmpty {
          Text(details)
            .font(Theme.Style.small)
            .foregroundStyle(Theme.ink2)
        }
      }
      .multilineTextAlignment(.leading)
    } icon: {
      SettingIcon(symbol: "waveform")
    }
    .labelStyle(RowLabelStyle())
    .accessibilityElement(children: .combine)
  }
}

/// Let the person choose what a Transcription starts with, as rows of a section: its options and
/// the Tags of the Recording. The form has to be in a `NavigationStack`.
struct OptionRows: View {
  let library: Library<SpeechModel>
  @Binding var options: TranscriptionOptions
  @Binding var tags: Set<Tag.ID>

  /// Whether the text is there already, and there is only to say how it is shown.
  var hasTranscript = false

  var body: some View {
    OptionRow(title: "Timestamps", symbol: "clock", isOn: $options.includesTimestamps)
    // Nothing more is done to a Recording that has its Transcript.
    if !hasTranscript {
      OptionRow(title: "Detect Speakers", symbol: "person.2", isOn: $options.detectsSpeakers)
      // It means nothing without that, and is not kept then.
      if options.detectsSpeakers {
        SpeakerLimitRow(limit: $options.speakerLimit, symbol: "number")
      }
    }
    TagsRow(library: library, picked: $tags)
  }
}

/// Turn one option on or off.
private struct OptionRow: View {
  let title: String
  let symbol: String
  @Binding var isOn: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let label = SettingLabel(title: title, symbol: symbol)
    Group {
      if typeSize.isAccessibilitySize {
        // The switch goes below, since beside it the word would be broken in two.
        VStack(alignment: .leading, spacing: Theme.Distance.close) {
          label
            .accessibilityHidden(true)
          Toggle(title, isOn: $isOn)
            .labelsHidden()
        }
      } else {
        Toggle(isOn: $isOn) { label }
      }
    }
    .tint(Theme.blueFill)
  }
}

/// Name what a row of a form is about, with a symbol before it.
struct SettingLabel: View {
  let title: String
  let symbol: String

  var body: some View {
    Label {
      Text(title)
        .foregroundStyle(Theme.ink)
    } icon: {
      SettingIcon(symbol: symbol)
    }
    .labelStyle(RowLabelStyle())
  }
}

/// Show the symbol of such a row. It is not blue, since a tap on it does nothing. One wider
/// than the column reaches out of it on both sides, for the words of all rows to begin at one
/// line.
struct SettingIcon: View {
  let symbol: String

  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .body) private var column = Theme.Distance.iconColumn

  var body: some View {
    Image(systemName: symbol)
      .foregroundStyle(Theme.ink2)
      .frame(width: typeSize.isAccessibilitySize ? nil : column)
      .accessibilityHidden(true)
  }
}
