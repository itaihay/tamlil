import SwiftUI
import TamlilCore

/// Ask how many Speakers there are before they are detected in a finished Entry for the first time.
/// Trying again asks nothing, and goes by what was chosen here. Closing it starts nothing.
struct DetectSpeakersSheet: View {
  /// Called with the number, or `nil` for Automatic, when the person starts the Speaker Detection.
  let start: (Int?) -> Void

  /// Called when the person backs out.
  let close: () -> Void

  @State private var limit: Int?

  init(start: @escaping (Int?) -> Void, close: @escaping () -> Void) {
    self.start = start
    self.close = close
  }

  var body: some View {
    OptionsSheet(
      title: "Detect Speakers", cancelTitle: "Close", cancel: close,
      mainTitle: "Detect Speakers", main: { start(limit) }, detent: .medium
    ) {
      Section { SpeakerLimitRow(limit: $limit) }
        .sheetCells()
    }
  }
}
