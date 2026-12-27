import SwiftUI
import TamlilCore

/// Show one Entry in whose Transcript a search found the words: its name, the first
/// line that has them, set as a line of a Transcript is with its time beside it, and
/// below that when it was added, how long it is, its Folder if there are several, and
/// how many Matches there are.
struct FoundEntryRow: View {
  let found: FoundEntry

  /// What was found in its Transcript.
  let spoken: SpokenMatches

  /// The moment that decides whether it was added today.
  let now: Date

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
      Text(AttributedString(found.entry.name, highlighting: found.nameRanges))
        .font(Theme.Style.entryName)
        .foregroundStyle(Theme.ink)
      line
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
  private var line: some View {
    let isLarge = typeSize.isAccessibilitySize
    let layout =
      isLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Distance.rowLines))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Distance.besideTime))
    return layout {
      Text(spoken.firstSegment.startText)
        .font(Theme.Style.time)
        .foregroundStyle(Theme.ink3)
        .fixedSize()
      Text(excerpt)
        .font(Theme.Style.foundLine)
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
      let name = "\u{2068}\(folderName)\u{2069}"
      text = Text("\(text) · \(Image(systemName: "folder")) \(name)")
    }
    return Text("\(text) · \(spoken.countText)")
  }

  /// The text of that line, leaving out words at its start if they would push the
  /// Match out of the lines there are.
  private var excerpt: AttributedString {
    let text = spoken.firstSegment.text
    let match = spoken.range.lowerBound
    var start = text.startIndex
    if let earliest = text.index(match, offsetBy: -30, limitedBy: start), earliest > start {
      let space = text[earliest..<match].firstIndex(of: " ")
      start = space.map { text.index(after: $0) } ?? match
    }
    return AttributedString(start > text.startIndex ? "…" : "")
      + AttributedString(text, from: start, highlighting: [spoken.range])
  }
}
