import SwiftUI
import TamlilCore
import UIKit

/// Show a Transcript, with or without timestamps, and the two ways of taking
/// it out of the app.
///
/// Copy and Share are handed the very string that is on screen, so that
/// what a person reads and what they pass on cannot drift apart.
struct TranscriptView: View {
  let transcript: Transcript
  let includesTimestamps: Bool

  /// Called when the person shows or hides the timestamps, with whether they
  /// are to be included from then on.
  let includeTimestamps: (Bool) -> Void

  var body: some View {
    if transcript.segments.isEmpty {
      Text("No speech found.")
    } else {
      let shown = transcript.text(includingTimestamps: includesTimestamps)

      VStack(spacing: 16) {
        ScrollView {
          Text(shown)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The text is Hebrew, so it starts at the right edge whatever the
        // language of the interface around it.
        .environment(\.layoutDirection, .rightToLeft)

        // On a line of its own, because the three do not fit beside each other
        // on every phone.
        Button(includesTimestamps ? "Hide Timestamps" : "Show Timestamps", systemImage: "clock") {
          includeTimestamps(!includesTimestamps)
        }
        .buttonStyle(.bordered)

        HStack(spacing: 24) {
          Button("Copy", systemImage: "document.on.document") {
            UIPasteboard.general.string = shown
          }
          ShareLink(item: shown)
        }
        .buttonStyle(.bordered)
      }
    }
  }
}
