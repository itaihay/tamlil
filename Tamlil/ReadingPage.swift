import SwiftUI
import TamlilCore

/// Lay out the page of one open Recording, which scrolls as a whole: its heading, what
/// belongs right under that, a line, and then its text or what stands in its place.
///
/// The name is in the page and not in the bar, which shows it once the heading has been
/// scrolled away. What can be done with the Recording is the caller's to put in the
/// system's bar at the bottom, clear of which the page then scrolls.
struct ReadingPage<Heading: View, UnderHeading: View, Content: View>: View {
  /// The name in the heading, for the bar.
  let name: String

  /// What the bar says until the heading has been scrolled away, if the page has a name of
  /// its own besides that of the Recording.
  var pageTitle = ""

  /// What goes below the name in the bar, if anything has to stay in sight.
  var subtitle = ""

  /// What the caller scrolls the page with. The Segments are scrolled to by their index.
  @Binding var position: ScrollPosition

  @ViewBuilder let heading: Heading

  /// What concerns the whole Recording and is used while reading it, or nothing.
  @ViewBuilder let underHeading: UnderHeading

  /// The text, with a view of its own for each Segment, so that only those in view are
  /// laid out.
  @ViewBuilder let content: Content

  /// How far the page has to be scrolled for the heading to be gone.
  @State private var headingHeight: CGFloat = 0

  @State private var isHeadingGone = false

  var body: some View {
    let headingEnd = headingHeight

    ScrollView {
      // Lazy, because a Transcript may run to hours. All of it in one, so that a Segment
      // can be scrolled to that was never in view.
      LazyVStack(alignment: .leading, spacing: Theme.Distance.segments) {
        heading
          .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.height
          } action: { height in
            headingHeight = height
          }
        underHeading
        Divider()
          .overlay(Theme.line)
        content
      }
      .scrollTargetLayout()
      .padding(.horizontal, Theme.Distance.pageMargin)
      .padding(.vertical, Theme.Distance.close)
    }
    .scrollPosition($position)
    .onScrollGeometryChange(for: Bool.self) { geometry in
      geometry.contentOffset.y + geometry.contentInsets.top > headingEnd
    } action: { _, isGone in
      isHeadingGone = isGone
    }
    .navigationTitle(isHeadingGone ? name : pageTitle)
    .navigationSubtitle(isHeadingGone ? subtitle : "")
  }
}

/// Show the name of an open Recording as the heading of its page, with what else is
/// known of it below.
struct RecordingHeading: View {
  /// What a person can change about an Entry from its heading.
  struct Changes {
    let rename: () -> Void

    /// Put Tags on it or take them off.
    let tag: () -> Void
  }

  let name: String

  /// The line below the name, such as when it was added and how long it is.
  var details: Text?

  var tags: [Tag] = []

  /// What tapping the name and the Tags does, or `nil` for a Recording that is not in
  /// the Library. That one has no Tags either.
  var changes: Changes?

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
      if let changes {
        Menu {
          ChangeButtons(changes: changes)
        } label: {
          HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.close) {
            title
            Image(systemName: "chevron.down")
              .font(Theme.Style.small)
              .foregroundStyle(Theme.faint)
              .accessibilityHidden(true)
          }
          .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
      } else {
        title
          .accessibilityAddTraits(.isHeader)
      }
      if let details {
        details
          .font(Theme.Style.detail)
          .foregroundStyle(Theme.ink2)
      }
      if let changes {
        TagsButton(tags: tags, action: changes.tag)
          .frame(minHeight: Theme.Distance.touchTarget)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var title: some View {
    Text(name)
      .font(Theme.Style.openName)
      .foregroundStyle(Theme.ink)
      .multilineTextAlignment(.leading)
  }
}

/// Offer what can be changed about an Entry, in a menu.
struct ChangeButtons: View {
  let changes: RecordingHeading.Changes

  var body: some View {
    Button("Rename", systemImage: "pencil", action: changes.rename)
    Button("Tags", systemImage: "tag", action: changes.tag)
  }
}

/// Show the Tags of an open Entry, or where to add the first, as the button that opens
/// their list.
struct TagsButton: View {
  let tags: [Tag]
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Group {
        if tags.isEmpty {
          Label("Add Tags", systemImage: "tag")
        } else {
          TagLine(tags: tags)
        }
      }
      .contentShape(.rect)
    }
    .font(Theme.Style.detail)
    .buttonStyle(.borderless)
  }
}

/// Set one Segment as a paragraph of a Transcript, with its time beside it and out of
/// the sentence.
struct SegmentParagraph: View {
  /// What was said, with whatever is highlighted in it.
  let text: AttributedString

  /// When it was said, or `nil` for the text to take the whole width.
  let time: String?

  /// The time of the last Segment there is. No other is longer, so every paragraph leaves
  /// room for it, and all texts start at one line.
  let latestTime: String?

  var ink = Theme.ink

  @Environment(TextSizeSetting.self) private var textSize: TextSizeSetting?
  @Environment(\.dynamicTypeSize) private var typeSize

  /// The space between lines at the phone's text size.
  @ScaledMetric(relativeTo: .body) private var lineSpacing = Theme.Distance.transcriptLines

  var body: some View {
    let size = textSize?.size ?? .standard

    // In the largest text the time goes above, where it does not take half of the width.
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Distance.rowLines))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Distance.besideTime))
    layout {
      if let time {
        ZStack(alignment: .leading) {
          Text(latestTime ?? time)
            .hidden()
          Text(time)
            .foregroundStyle(Theme.ink3)
        }
        .font(Theme.Style.time)
        .fixedSize()
        .textSelection(.disabled)
      }
      Text(text)
        .font(Theme.Style.transcript(size))
        .lineSpacing(lineSpacing * size.scale)
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    // One stop for VoiceOver, which reads the time and then what was said.
    .accessibilityElement(children: .combine)
    // The text is Hebrew, so it starts at the right edge whatever the language of the
    // interface around it.
    .environment(\.layoutDirection, .rightToLeft)
  }
}
