import SwiftUI
import TamlilCore

/// Say above a Transcript where its Speaker Detection stands: that it is waiting or how far it is,
/// with a button that stops it and keeps the text, or that it did not come about, with a button
/// that asks for it again. Once the labels are there it is nothing.
struct SpeakerStanding: View {
  let speakers: SpeakerState

  /// How much of the whole Transcription is done, from 0 to 1, while it is running.
  let progress: Double

  let cancel: () -> Void

  /// What Detect Speakers does, or `nil` if that is not offered.
  let detect: (() -> Void)?

  var body: some View {
    if speakers.isUnderway {
      if let standing = speakers.standing {
        VStack(alignment: .leading, spacing: 0) {
          TranscriptionStanding(
            standing: standing, symbol: "person.2",
            progress: speakers == .waiting ? nil : progress)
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
      }
    } else {
      VStack(alignment: .leading, spacing: 0) {
        // There is none after the person cancelled it, which they know.
        if let standing = speakers.standing { ended(standing) }
        if let detect {
          Button(action: detect) {
            Label("Detect Speakers", systemImage: "person.2")
          }
          .font(Theme.Style.detail)
          .multilineTextAlignment(.leading)
          .buttonStyle(.borderless)
          .frame(minHeight: Theme.Distance.touchTarget)
          // On its own there is room enough in what can be tapped, here and in the player above.
          .padding(.top, speakers.standing == nil ? -Theme.Distance.segments : 0)
        }
      }
    }
  }

  /// Say that it did not come about.
  private func ended(_ standing: Standing) -> some View {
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
