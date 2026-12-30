import SwiftUI
import TamlilCore

/// Let the person say how many Speakers there are at most, or leave that to Tamlil, as a row of a
/// form or a list.
struct SpeakerLimitRow: View {
  /// The number, or `nil` for Automatic.
  @Binding var limit: Int?

  /// What stands before the words, where the other rows have a symbol too.
  var symbol: String?

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let picker = Picker(selection: $limit) {
      Text("Automatic").tag(Int?.none)
      ForEach(Labelling.speakerLimits, id: \.self) { limit in
        Text("\(limit)").tag(Int?.some(limit))
      }
    } label: {
      label
    }
    .pickerStyle(.menu)
    .tint(Theme.blue)
    if typeSize.isAccessibilitySize {
      // The number goes below, since beside it the words would be broken in two.
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        label
          .accessibilityHidden(true)
        picker
          .labelsHidden()
      }
    } else {
      picker
    }
  }

  @ViewBuilder private var label: some View {
    let title = "Number of Speakers"
    if let symbol {
      SettingLabel(title: title, symbol: symbol)
    } else {
      Text(title)
        .foregroundStyle(Theme.ink)
    }
  }
}
