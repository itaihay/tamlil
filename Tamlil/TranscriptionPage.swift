import SwiftUI
import TamlilCore

/// Where the Transcription of a Recording stands while there is no Transcript to show.
enum TranscriptionStage {
  /// Nobody has asked for it yet.
  case notStarted

  case waiting

  /// This much of it is done, from 0 to 1.
  case running(Double)

  /// It ended without a Transcript, which is told in these words below this symbol.
  case unfinished(Standing, symbol: String)

  var standing: Standing {
    switch self {
    case .notStarted: .notStarted
    case .waiting: .waiting
    case .running: .running
    case .unfinished(let standing, _): standing
    }
  }

  /// How far it has got, if it is running.
  var fraction: Double? {
    if case .running(let fraction) = self { fraction } else { nil }
  }

  /// Whether it is still to come or still running, and so can be cancelled.
  var isUnderway: Bool {
    switch self {
    case .waiting, .running: true
    case .notStarted, .unfinished: false
    }
  }
}

/// Show the page of a Recording that has no Transcript yet: only how far its Transcription
/// is, why it did not finish, or that it is yet to be started.
///
/// It is laid out as the page of the finished Transcript, which then takes its place
/// without a jump.
struct TranscriptionPage<Heading: View>: View {
  /// The name of the Recording, for the bar once the heading is scrolled away.
  let name: String

  /// What the bar says until then, if anything.
  var pageTitle = ""

  let stage: TranscriptionStage

  /// The player of the Recording, which can be heard whatever becomes of the
  /// Transcription.
  let player: PlayerView

  let cancel: () -> Void

  /// What Transcribe does while it is not started.
  let start: () -> Void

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
      leaveText: {}, position: $position
    ) {
      heading
    } underHeading: {
      if stage.isUnderway {
        TranscriptionStanding(standing: stage.standing, progress: stage.fraction)
      }
    } content: {
      switch stage {
      case .notStarted:
        standstill(stage.standing, symbol: "circle.dashed", color: Theme.ink2) {
          mainButton("Transcribe", symbol: "waveform", action: start)
        }
      case .unfinished(let standing, let symbol):
        standstill(standing, symbol: symbol, color: Theme.warning) {
          if let tryAgain {
            mainButton("Try Again", symbol: "arrow.clockwise", action: tryAgain)
          }
        }
      case .waiting, .running: EmptyView()
      }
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
    .onChange(of: stage.standing, initial: true) { announce() }
  }

  /// How far a running Transcription is, for the bar, since in the largest text what is
  /// under the heading may be scrolled away with it.
  private var subtitle: String {
    stage.fraction.map { "\(stage.standing.title) \(percentageText($0))" } ?? ""
  }

  /// Say why there is no Transcript and none is on its way, above the `button` that changes that.
  private func standstill(
    _ standing: Standing, symbol: String, color: Color, @ViewBuilder button: () -> some View
  ) -> some View {
    VStack(spacing: 0) {
      EmptyPage(
        title: standing.title, symbol: symbol, advice: standing.explanation, symbolColor: color)
      button()
    }
    .frame(maxWidth: .infinity)
  }

  private func mainButton(
    _ title: String, symbol: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      // Without the symbol in very large text, where the word would be broken in two beside it.
      ViewThatFits(in: .horizontal) {
        Label(title, systemImage: symbol)
        Text(title)
      }
      .font(Theme.Style.entryName)
    }
    .buttonStyle(ProminentButtonStyle())
    .buttonBorderShape(.capsule)
    .controlSize(.large)
  }

  /// Have VoiceOver say where the Transcription stands.
  private func announce() {
    var announcement = AttributedString(
      stage.standing.spokenText(progress: stage.fraction))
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
