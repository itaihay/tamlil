import SwiftUI
import TamlilCore

/// Where the Transcription of a Recording stands while there is no Transcript to show.
enum TranscriptionStage {
  case waiting

  /// It has got this far.
  case running(TranscriptionUpdate)

  /// It ended without a Transcript, which is told in these words below this symbol.
  case unfinished(Standing, symbol: String)

  var standing: Standing {
    switch self {
    case .waiting: .waiting
    case .running: .running
    case .unfinished(let standing, _): standing
    }
  }

  /// How far it has got, if it is running.
  var update: TranscriptionUpdate? {
    if case .running(let update) = self { update } else { nil }
  }

  /// Whether it is still to come or still running, and so can be cancelled.
  var isUnderway: Bool {
    if case .unfinished = self { false } else { true }
  }
}

/// Show the page of a Recording that has no Transcript yet: how far its Transcription is,
/// with the text recognized so far, or why it did not finish.
///
/// It is laid out as the page of the finished Transcript, which then takes its place
/// without a jump: give that one `place` to open at.
struct TranscriptionPage<Heading: View>: View {
  /// The name of the Recording, for the bar once the heading is scrolled away.
  let name: String

  /// What the bar says until then, if anything.
  var pageTitle = ""

  let stage: TranscriptionStage

  /// The player of the Recording, which can be heard whatever becomes of the
  /// Transcription.
  let player: PlayerView

  /// Whether each Segment has its time beside it, as it will in the Transcript.
  let includesTimestamps: Bool

  /// Where the person is in the live text. The caller keeps it, since this page is gone
  /// by the time it is needed.
  @Binding var place: ReadingPlace

  let cancel: () -> Void

  /// What Try Again does, or `nil` if there is no trying again.
  var tryAgain: (() -> Void)?

  /// What saving the Recording does, or `nil` if it is saved or cannot be.
  var save: (() -> Void)?

  /// What the page begins with, most often a `RecordingHeading`.
  @ViewBuilder let heading: Heading

  @State private var position = ScrollPosition(edge: .top)

  var body: some View {
    ReadingPage(
      name: name, pageTitle: pageTitle, subtitle: subtitle, player: player,
      leaveText: { place.isFollowing = false }, position: $position
    ) {
      heading
    } underHeading: {
      if stage.isUnderway {
        TranscriptionStanding(standing: stage.standing, progress: stage.update?.fraction)
      }
    } content: {
      switch stage {
      case .waiting:
        EmptyView()
      case .running(let update):
        LiveParagraphs(text: update.text, includesTimestamps: includesTimestamps)
      case .unfinished(let standing, let symbol):
        unfinished(standing, symbol: symbol)
      }
    }
    .following(stage.update?.text, position: $position, place: $place)
    .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.2) { segments in
      // None is while a single Segment fills the screen, and the last one known is near.
      if let first = segments.min() { place.firstSegment = first }
    }
    .toolbar {
      if stage.isUnderway || save != nil {
        // One on each side, for the bar to stand in the middle.
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItemGroup(placement: .bottomBar) {
          if let save {
            // Beside the other button, all of its name would not fit on a narrow phone.
            SaveButton(isShort: stage.isUnderway, save: save)
          }
          if stage.isUnderway {
            Button(role: .destructive, action: cancel) {
              BarButtonLabel(title: "Cancel Transcription", symbol: "xmark", color: Theme.danger)
            }
            .tint(Theme.danger)
          }
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
      }
    }
    // The words are other ones only when the stage is, and not whenever a running
    // Transcription gets further.
    .onChange(of: stage.standing, initial: true) {
      let isRunning = stage.update != nil
      place = ReadingPlace(isFollowing: isRunning)
      position.scrollTo(edge: isRunning ? .bottom : .top)
      announce()
    }
  }

  /// How far a running Transcription is, for the bar, since what is under the heading
  /// scrolls away with it while the page follows new text.
  private var subtitle: String {
    stage.update.map { "\(stage.standing.title) \(percentageText($0.fraction))" } ?? ""
  }

  /// Say why there is no Transcript, and offer to try again.
  private func unfinished(_ standing: Standing, symbol: String) -> some View {
    VStack(spacing: 0) {
      EmptyPage(
        title: standing.title, symbol: symbol, advice: standing.explanation,
        symbolColor: Theme.warning)
      if let tryAgain {
        Button(action: tryAgain) {
          Label("Try Again", systemImage: "arrow.clockwise")
            .font(Theme.Style.entryName)
        }
        .buttonStyle(ProminentButtonStyle())
        .buttonBorderShape(.capsule)
        .controlSize(.large)
      }
    }
    .frame(maxWidth: .infinity)
  }

  /// Have VoiceOver say where the Transcription stands.
  private func announce() {
    var announcement = AttributedString(
      stage.standing.spokenText(progress: stage.update?.fraction))
    // Otherwise lost to what VoiceOver says of a screen that opens at the same time.
    announcement.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(announcement).post()
  }
}

/// Show where a Transcription or a Summary that is underway stands: how far it is, in
/// violet, if it is running, and that nobody has to stay for it.
struct TranscriptionStanding: View {
  let standing: Standing

  /// What stands before its title while it is running.
  var symbol = "waveform"

  /// How much of the work is done, from 0 to 1, or `nil` before its turn.
  let progress: Double?

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.close) {
      heading
      if let progress {
        ProgressBar(fraction: progress)
      }
      Text(standing.explanation)
        .font(Theme.Style.small)
        .foregroundStyle(Theme.ink2)
        .multilineTextAlignment(.leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // One stop for VoiceOver. The percentage is its value, and not said to change often,
    // so that it is read when the person comes here and not each time it moves.
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(standing.spokenText())
    .accessibilityValue(progress.map(percentageText) ?? "")
  }

  private var heading: some View {
    // In the largest text one below the other, where the words would be broken beside the
    // symbol.
    let layout = typeSize.sideBySide(
      alignment: .firstTextBaseline, spacing: Theme.Distance.besideText)
    let titleLayout = typeSize.sideBySide(
      alignment: .firstTextBaseline, spacing: Theme.Distance.close)
    return layout {
      titleLayout {
        Image(systemName: progress == nil ? "clock" : symbol)
          .foregroundStyle(progress == nil ? Theme.ink2 : Theme.violet)
        Text(standing.title)
          .foregroundStyle(Theme.ink)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let progress {
        Text(percentageText(progress))
          .font(Theme.Style.progress)
          .foregroundStyle(Theme.violet)
      }
    }
    .font(Theme.Style.entryName)
  }
}

/// Draw how far something is, which moves without an animation of its own.
struct ProgressBar: View {
  /// From 0 to 1.
  let fraction: Double

  var body: some View {
    GeometryReader { geometry in
      Rectangle()
        .fill(Theme.violetFill)
        .frame(width: geometry.size.width * min(max(fraction, 0), 1))
    }
    .frame(height: Theme.Distance.progressBar)
    .background(Theme.fill)
    .clipShape(.capsule)
  }
}
