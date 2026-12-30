import SwiftUI
import TamlilCore

/// Show one Recording in the list, an Entry or an Unsaved Recording: its name, the opening line
/// of its Transcript if there is one, and on the line below when it was added, how long it is
/// and its Tags. At its end is where its Transcription stands, unless it is finished. In a list
/// from several places the name of its Folder is below. An Entry whose Transcript has the words
/// of a search is a `FoundEntryRow` instead.
struct RecordingRow: View {
  let recording: any KeptRecording

  /// Where a search found the words in its name.
  var nameRanges: [Range<String.Index>] = []

  /// The name of the Folder it is in, if that is to be shown.
  var folderName: String?

  /// The moment that decides whether it was added today.
  let now: Date

  /// Whether the row has a wash behind it, on which the usual inks are too faint.
  let isOnWash: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  /// Whether text is so large that what is side by side goes one below the other.
  private var isStacked: Bool { typeSize.isAccessibilitySize }

  var body: some View {
    let layout = typeSize.sideBySide(spacing: Theme.Distance.besideText)
    layout {
      VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
        Text(AttributedString(recording.name, highlighting: nameRanges))
          .font(Theme.Style.entryName)
          .foregroundStyle(Theme.ink)
        if let line = recording.openingLine {
          Text(line)
            .font(Theme.Style.detail)
            .foregroundStyle(quiet)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The text is Hebrew, so it starts at the right edge whatever the language
            // of the interface around it.
            .environment(\.layoutDirection, .rightToLeft)
        }
        details
        if let text = recording.summaryText {
          Label(text, systemImage: "list.bullet.clipboard")
            .labelStyle(CloseLabelStyle())
            .font(Theme.Style.state)
            .foregroundStyle(summaryColor)
        }
        if let text = recording.anotherTranscriptionText {
          Label(text, systemImage: "waveform")
            .labelStyle(CloseLabelStyle())
            .font(Theme.Style.state)
            .foregroundStyle(anotherColor)
        }
        if let folderName {
          Label(folderName, systemImage: "folder")
            .labelStyle(CloseLabelStyle())
            .font(Theme.Style.small)
            .foregroundStyle(quiet)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let text = recording.stateText {
        state(text)
      }
    }
    // Otherwise the line below a row with a labelled icon starts further in.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    .accessibilityElement(children: .combine)
  }

  /// What is known about the Recording, on one line. Its Tags come last, because they are
  /// what is cut off when it does not fit. Beside a state, which takes much of the width,
  /// they go below instead, and in the largest text they do always.
  private var details: some View {
    Group {
      if isStacked {
        VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
          added
          if !recording.tags.isEmpty { TagLine(tags: recording.tags, wraps: true) }
        }
      } else if recording.tags.isEmpty {
        added
      } else if recording.stateText == nil {
        addedAndTags
      } else {
        ViewThatFits(in: .horizontal) {
          addedAndTags
          VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
            added
            TagLine(tags: recording.tags)
          }
        }
      }
    }
    .font(Theme.Style.small)
    .foregroundStyle(quiet)
  }

  private var added: some View {
    Text(recording.addedText(now: now))
      .foregroundStyle(isOnWash ? Theme.inkOnWash : Theme.ink3)
      .lineLimit(isStacked ? nil : 1)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var addedAndTags: some View {
    HStack(spacing: Theme.Distance.besideIcon) {
      added
        .layoutPriority(1)
      Text(verbatim: "·")
        .accessibilityHidden(true)
      TagLine(tags: recording.tags)
    }
  }

  /// Show where the Transcription or the Speaker Detection stands, which is `text`, beside its
  /// symbol.
  private func state(_ text: String) -> some View {
    HStack(spacing: Theme.Distance.besideIcon) {
      if let symbol {
        Image(systemName: symbol)
          .accessibilityHidden(true)
      }
      // The violet band says that it is running, and the percentage is what changes.
      Text(recording.isRunning ? recording.progressText : text)
        .lineLimit(isStacked ? nil : 1)
        .accessibilityLabel(text)
    }
    .font(Theme.Style.state)
    .foregroundStyle((recording.isRunning ? Theme.violet : recording.state.color) ?? quiet)
    .layoutPriority(1)
  }

  /// The symbol for that. One that waits for its Speakers looks like one that waits for its text.
  private var symbol: String? {
    if recording.isRunning { return recording.state == .transcribing ? "waveform" : "person.2" }
    return recording.isWaiting ? Entry.State.waiting.symbol : recording.state.symbol
  }

  /// The colour of what is said about its Summary.
  private var summaryColor: Color {
    switch recording.summaryStage {
    case .making where !isOnWash: Theme.violet
    case .ended: Theme.warning
    case .idle, .waiting, .making: quiet
    }
  }

  /// The colour of what is said about another Transcript of it.
  private var anotherColor: Color {
    switch recording.anotherTranscription {
    case .running where !isOnWash: Theme.violet
    case .failed: Theme.warning
    case .none, .waiting, .running: quiet
    }
  }

  /// The colour of what is said about the Recording below its name.
  private var quiet: Color { isOnWash ? Theme.inkOnWash : Theme.ink2 }
}

/// Draw what is behind the row of a Recording: the page or, while its Transcription is
/// running, a band with a line along its foot that grows as it goes. Both are blue
/// for the Entry the person has just jumped to, and for one that is selected.
struct RecordingBackground: View {
  /// How far its Transcription is, or `nil` while it is not running.
  let progress: Double?

  let isHighlighted: Bool

  var body: some View {
    if let progress {
      (isHighlighted ? Theme.blueWash : Theme.violetWash)
        .overlay(alignment: .bottom) {
          GeometryReader { foot in
            Theme.violetFill
              .frame(width: foot.size.width * min(max(progress, 0), 1))
          }
          .frame(height: Theme.Distance.bandFoot)
        }
        .clipShape(.rect(cornerRadius: Theme.Corner.band))
        .padding(.horizontal, Theme.Distance.bandInset)
        .background(Theme.paper)
    } else {
      isHighlighted ? Theme.blueWash : Theme.paper
    }
  }
}

extension Entry.State {
  /// The symbol beside the words for this state, or `nil` for a finished Entry, which
  /// has neither.
  var symbol: String? {
    switch self {
    case .notStarted: "circle.dashed"
    case .waiting: "clock"
    case .transcribing: "waveform"
    case .finished: nil
    case .failed: "exclamationmark.octagon"
    case .cancelled: "xmark.circle"
    case .interrupted: "exclamationmark.triangle"
    }
  }

  /// The colour of both, or `nil` for a state that is nothing to look at.
  var color: Color? {
    switch self {
    case .notStarted, .waiting, .finished: nil
    case .transcribing: Theme.violet
    case .failed, .cancelled, .interrupted: Theme.warning
    }
  }
}
