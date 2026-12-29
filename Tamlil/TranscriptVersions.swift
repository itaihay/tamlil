import SwiftUI
import TamlilCore

/// Say which speech model made the Transcript that is shown and how long that took, and let the
/// person switch to that of another model or have one made. While another is being made, say how
/// far it is.
///
/// It says nothing of models as long as there is nothing to choose, as for everybody who never
/// downloaded the larger one.
struct TranscriptVersions: View {
  let recording: any KeptRecording
  let keeper: any RecordingKeeper

  @Environment(SpeechModels.self) private var models
  @Environment(\.dynamicTypeSize) private var typeSize

  /// The Transcripts there are. They are looked up on disk, and so not each time that another
  /// has got a little further.
  @State private var versions: [TranscriptVersion] = []

  var body: some View {
    // Never empty, since nothing would appear then to look them up.
    VStack(alignment: .leading, spacing: 0) { content }
      .onAppear { versions = keeper.versions(of: recording.id) }
      .onChange(of: recording.anotherTranscription.isUnderway) {
        versions = keeper.versions(of: recording.id)
        if case .failed(let failure) = recording.anotherTranscription {
          AccessibilityNotification.Announcement(failure.message).post()
        }
      }
  }

  @ViewBuilder private var content: some View {
    let others = models.available.filter { model in !versions.contains { $0.model == model } }
    let another = recording.anotherTranscription
    if let standing = another.standing {
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        TranscriptionStanding(standing: standing, progress: another.fraction)
        Button("Cancel", role: .destructive) {
          keeper.cancelAnotherTranscription(of: recording.id)
        }
        .font(Theme.Style.body)
        .foregroundStyle(Theme.danger)
        .frame(minHeight: Theme.Distance.touchTarget)
        .accessibilityLabel("Cancel transcribing again")
      }
    } else {
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        if versions.count > 1 || !versions.isEmpty && !others.isEmpty { menu(others: others) }
        if case .failed(let failure) = another {
          Label(failure.message, systemImage: "exclamationmark.triangle")
            .labelStyle(CloseLabelStyle())
            .font(Theme.Style.small)
            .foregroundStyle(Theme.warning)
        }
      }
    }
  }

  private func menu(others: [ModelID]) -> some View {
    // One from before there were several models does not say which made it.
    let shown = versions.first { $0.model == recording.shownModel } ?? versions.first
    return Menu {
      if versions.count > 1 {
        Section("Show the Transcript By") {
          ForEach(versions) { version in
            Button {
              keeper.show(version.model, in: recording.id)
            } label: {
              // The system puts what is second below the name.
              Text(SpeechModelOption.name(of: version.model))
              if let time = version.timeTakenText { Text(time) }
              if version == shown { Image(systemName: "checkmark") }
            }
          }
        }
      }
      ForEach(others, id: \.self) { model in
        Button(
          "Transcribe with \(SpeechModelOption.name(of: model))", systemImage: "waveform"
        ) {
          keeper.transcribe(recording.id, with: model)
        }
        // Not while its Speakers are being detected, which would be shown in either.
        .disabled(recording.isUnderway)
      }
    } label: {
      let layout = typeSize.sideBySide(
        alignment: .firstTextBaseline, spacing: Theme.Distance.close)
      layout {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.besideIcon) {
          Text(shown.map { SpeechModelOption.name(of: $0.model) } ?? "Speech model")
          Image(systemName: "chevron.up.chevron.down")
            .imageScale(.small)
            .accessibilityHidden(true)
        }
        .foregroundStyle(Theme.blue)
        if let time = shown?.timeTakenText {
          Text(time)
            .foregroundStyle(Theme.ink2)
        }
      }
      .font(Theme.Style.detail)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, minHeight: Theme.Distance.touchTarget, alignment: .leading)
      .contentShape(.rect)
    }
    .accessibilityHint("Offers the other speech model")
  }
}
