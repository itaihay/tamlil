import SwiftUI
import TamlilCore
import UIKit

/// Show a Transcript, with the two ways of taking it out of the app.
///
/// Copy and Share are handed the very string that is on screen, so that
/// what a person reads and what they pass on cannot drift apart.
struct TranscriptView: View {
  let transcript: Transcript

  var body: some View {
    if transcript.segments.isEmpty {
      Text("No speech found.")
    } else {
      let shown = transcript.text(includingTimestamps: true)

      VStack(spacing: 16) {
        ScrollView {
          Text(shown)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The text is Hebrew, so it starts at the right edge whatever the
        // language of the interface around it.
        .environment(\.layoutDirection, .rightToLeft)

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
