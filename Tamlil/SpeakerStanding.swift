import SwiftUI
import TamlilCore

/// Say above a Transcript where its Speaker Detection stands: how far it is, with a button that
/// stops it and keeps the text, or that it did not come about. Once the labels are there it is
/// nothing.
struct SpeakerStanding: View {
  let speakers: SpeakerState

  /// How much of the whole Transcription is done, from 0 to 1, while it is running.
  let progress: Double

  let cancel: () -> Void

  var body: some View {
    if let standing = speakers.standing {
      if speakers.isUnderway {
        VStack(alignment: .leading, spacing: 0) {
          TranscriptionStanding(standing: standing, symbol: "person.2", progress: progress)
          Button(role: .destructive, action: cancel) {
            // In the largest text it takes several lines, which the button would center.
            Text("Cancel Speaker Detection")
              .multilineTextAlignment(.leading)
          }
          .font(Theme.Style.detail)
          .buttonStyle(.borderless)
          .tint(Theme.danger)
          .frame(minHeight: Theme.Distance.touchTarget)
        }
      } else {
        Label {
          VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
            Text(standing.title)
              .font(Theme.Style.body)
              .foregroundStyle(Theme.ink)
            Text(standing.explanation)
              .font(Theme.Style.small)
              .foregroundStyle(Theme.ink2)
          }
          .multilineTextAlignment(.leading)
        } icon: {
          Image(systemName: "exclamationmark.triangle")
            .foregroundStyle(Theme.warning)
            .accessibilityHidden(true)
        }
        .labelStyle(RowLabelStyle())
        .accessibilityElement(children: .combine)
      }
    }
  }
}
