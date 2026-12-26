import SwiftUI
import TamlilCore

/// Show one Entry in whose Transcript or Summary a search found the words: its name, the
/// first line that has them, set as a line of a Transcript is with its time beside it, or
/// as one of a Summary with a word that says so, and
/// below that when it was added, how long it is, its Folder if there are several, and
/// how many Matches there are.
struct FoundEntryRow: View {
  /// The line that has the words, and how it is presented.
  struct Line {
    let text: String

    /// The part of `text` that the first Match covers.
    let range: Range<String.Index>

    let countText: String

    /// When it was said, or `nil` for a line of a Summary, which nobody may have said.
    let time: String?

    init(_ spoken: SpokenMatches) {
      text = spoken.firstSegment.text
      range = spoken.range
      countText = spoken.countText
      time = spoken.firstSegment.startText
    }

    init(_ written: WrittenMatches) {
      text = written.line
      range = written.range
      countText = written.countText
      time = nil
    }
  }

  let found: FoundEntry
  let line: Line

  /// The moment that decides whether it was added today.
  let now: Date

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
      Text(AttributedString(found.entry.name, highlighting: found.nameRanges))
        .font(Theme.Style.entryName)
        .foregroundStyle(Theme.ink)
      if line.time == nil {
        Label("From the summary", systemImage: "list.bullet.clipboard")
          .labelStyle(CloseLabelStyle())
          .font(Theme.Style.small)
          .foregroundStyle(Theme.ink2)
      }
      lineWithTime
        // The text is Hebrew, so it starts at the right edge whatever the language
        // of the interface around it.
        .environment(\.layoutDirection, .rightToLeft)
      details
        .font(Theme.Style.small)
        .foregroundStyle(Theme.ink3)
    }
    // Otherwise the line below the row may start at the time, on the other side.
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
  }

  /// The line in which the first Match begins, with its time. In the largest text the
  /// time goes above it, where it does not take half of the width.
  private var lineWithTime: some View {
    let isLarge = typeSize.isAccessibilitySize
    let layout =
      isLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Distance.rowLines))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Distance.besideTime))
    return layout {
      if let time = line.time {
        Text(time)
          .font(Theme.Style.time)
          .foregroundStyle(Theme.ink3)
          .fixedSize()
      }
      Text(excerpt)
        .font(line.time == nil ? Theme.Style.body : Theme.Style.foundLine)
        .lineSpacing(Theme.Distance.foundLines)
        .foregroundStyle(Theme.ink)
        // So few words fit on a line of the largest text that two might end before
        // the Match.
        .lineLimit(isLarge ? 6 : 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// One text rather than several side by side, so that it wraps when it is large.
  private var details: Text {
    var text = Text(found.entry.addedText(now: now))
    if let folderName = found.folderName {
      // Isolated, or a Hebrew name would be mixed up with what is around it.
      text = Text("\(text)\(detailSeparator)\(Image(systemName: "folder")) \(isolated(folderName))")
    }
    return Text("\(text)\(detailSeparator)\(line.countText)")
  }

  /// The text of that line, leaving out words at its start if they would push the
  /// Match out of the lines there are.
  private var excerpt: AttributedString {
    let text = line.text
    let match = line.range.lowerBound
    var start = text.startIndex
    if let earliest = text.index(match, offsetBy: -30, limitedBy: start), earliest > start {
      let space = text[earliest..<match].firstIndex(of: " ")
      start = space.map { text.index(after: $0) } ?? match
    }
    return AttributedString(start > text.startIndex ? "…" : "")
      + AttributedString(text, from: start, highlighting: [line.range])
  }
}
