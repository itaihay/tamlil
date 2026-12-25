import SwiftUI
import TamlilCore
import UIKit

/// Show a Transcript, with or without timestamps, and the two ways of taking
/// it out of the app, with room beside them for whatever else can be done.
///
/// Copy and Share are handed the very string that is on screen, so that
/// what a person reads and what they pass on cannot drift apart.
struct TranscriptView<Actions: View>: View {
  let transcript: Transcript
  let includesTimestamps: Bool

  /// Called when the person shows or hides the timestamps, with whether they
  /// are to be included from then on.
  let includeTimestamps: (Bool) -> Void

  /// What else can be done with it, which is offered even when no speech was
  /// found and there is no text to take.
  @ViewBuilder let actions: Actions

  var body: some View {
    if transcript.segments.isEmpty {
      VStack(spacing: 16) {
        Text("No speech found.")
        actions
          .buttonStyle(.bordered)
      }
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

        // On lines of their own above and below Copy and Share, because they do
        // not all fit beside each other on every phone.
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

        actions
          .buttonStyle(.bordered)
      }
    }
  }
}

extension TranscriptView where Actions == EmptyView {
  /// Show a Transcript with nothing to do but copy it, share it, and show or
  /// hide its timestamps.
  init(
    transcript: Transcript, includesTimestamps: Bool, includeTimestamps: @escaping (Bool) -> Void
  ) {
    self.init(
      transcript: transcript, includesTimestamps: includesTimestamps,
      includeTimestamps: includeTimestamps
    ) {
      EmptyView()
    }
  }
}
