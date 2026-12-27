import SwiftUI
import TamlilCore

/// Show one Entry in the list: its name, the opening line of its Transcript if there is
/// one, and on the line below when it was added, how long it is and its Tags. At its
/// end is where its Transcription stands, unless it is finished. In a list from several
/// places the name of its Folder is below. One whose Transcript has the words of a
/// search is a `FoundEntryRow` instead.
struct EntryRow: View {
  let entry: Entry

  /// Where a search found the words in its name.
  let nameRanges: [Range<String.Index>]

  /// The name of the Folder it is in, if that is to be shown.
  let folderName: String?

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
        Text(AttributedString(entry.name, highlighting: nameRanges))
          .font(Theme.Style.entryName)
          .foregroundStyle(Theme.ink)
        if let line = entry.openingLine {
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
        if let text = entry.summaryText {
          Label(text, systemImage: "list.bullet.clipboard")
            .labelStyle(CloseLabelStyle())
            .font(Theme.Style.state)
            .foregroundStyle(summaryColor)
        }
        if let folderName {
          Label(folderName, systemImage: "folder")
            .labelStyle(CloseLabelStyle())
            .font(Theme.Style.small)
            .foregroundStyle(quiet)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let text = entry.stateText {
        state(text)
      }
    }
    // Otherwise the line below a row with a labelled icon starts further in.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    .accessibilityElement(children: .combine)
  }

  /// What is known about the Entry, on one line. Its Tags come last, because they are
  /// what is cut off when it does not fit. Beside a state, which takes much of the width,
  /// they go below instead, and in the largest text they do always.
  private var details: some View {
    Group {
      if isStacked {
        VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
          added
          if !entry.tags.isEmpty { TagLine(tags: entry.tags, wraps: true) }
        }
      } else if entry.tags.isEmpty {
        added
      } else if entry.stateText == nil {
        addedAndTags
      } else {
        ViewThatFits(in: .horizontal) {
          addedAndTags
          VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
            added
            TagLine(tags: entry.tags)
          }
        }
      }
    }
    .font(Theme.Style.small)
    .foregroundStyle(quiet)
  }

  private var added: some View {
    Text(entry.addedText(now: now))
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
      TagLine(tags: entry.tags)
    }
  }

  /// Show where the Transcription stands, which is `text`, beside its symbol.
  private func state(_ text: String) -> some View {
    HStack(spacing: Theme.Distance.besideIcon) {
      if let symbol = entry.state.symbol {
        Image(systemName: symbol)
          .accessibilityHidden(true)
      }
      // The violet band says that it is running, and the percentage is what changes.
      Text(entry.state == .transcribing ? entry.progressText : text)
        .lineLimit(isStacked ? nil : 1)
        .accessibilityLabel(text)
    }
    .font(Theme.Style.state)
    .foregroundStyle(entry.state.color ?? quiet)
    .layoutPriority(1)
  }

  /// The colour of what is said about its Summary.
  private var summaryColor: Color {
    switch entry.summaryStage {
    case .making where !isOnWash: Theme.violet
    case .ended: Theme.warning
    case .idle, .waiting, .making: quiet
    }
  }

  /// The colour of what is said about the Entry below its name.
  private var quiet: Color { isOnWash ? Theme.inkOnWash : Theme.ink2 }
}

/// Draw what is behind the row of an Entry: the page or, while its Transcription is
/// running, a band with a line along its foot that grows as it goes. Both are blue
/// for the Entry the person has just jumped to, and for one that is selected.
struct EntryBackground: View {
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
    case .waiting, .finished: nil
    case .transcribing: Theme.violet
    case .failed, .cancelled, .interrupted: Theme.warning
    }
  }
}
