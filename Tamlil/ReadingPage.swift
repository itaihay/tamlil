import SwiftUI
import TamlilCore

/// Lay out the page of one open Recording, which scrolls as a whole: its heading, its
/// player, what else belongs right under that, a line, and then its text or what stands in
/// its place.
///
/// The name is in the page and not in the bar, which shows it once it has been
/// scrolled away. What can be done with the Recording is the caller's to put in the
/// system's bar at the bottom, clear of which the page then scrolls. Above that is the
/// small bar of what is playing: another Recording, or this one once its player has been
/// scrolled away.
struct ReadingPage<Heading: View, UnderHeading: View, Content: View>: View {
  /// The name in the heading, for the bar.
  let name: String

  /// What the bar says until the name has been scrolled away, if the page has a name of
  /// its own besides that of the Recording.
  var pageTitle = ""

  /// What goes below the name in the bar, if anything has to stay in sight.
  var subtitle = ""

  let player: PlayerView

  /// What Follow Along does, while that is offered.
  var followAlong: (() -> Void)?

  /// Called when the person goes back up to the player from the small bar, for whatever
  /// moves the page by itself to stop.
  let leaveText: () -> Void

  /// What the caller scrolls the page with. The Segments are scrolled to by their index.
  @Binding var position: ScrollPosition

  @ViewBuilder let heading: Heading

  /// What else concerns the whole Recording, below the player, or nothing.
  @ViewBuilder let underHeading: UnderHeading

  /// The text, with a view of its own for each Segment, so that only those in view are
  /// laid out.
  @ViewBuilder let content: Content

  /// How much of the page the heading takes.
  @State private var headingHeight: CGFloat = 0

  @State private var isNameGone = false

  @State private var playerHeight: CGFloat = 0

  @State private var isPlayerGone = false

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    // The first line of the name is behind the bar by then. Until the bar has a title the
    // system leaves the page bright behind it, and the rest of the heading would lie under
    // the buttons.
    let nameEnd = min(headingHeight, Theme.Distance.touchTarget)
    // With more than half of it, the button to pause is gone.
    let playerMiddle = headingHeight + Theme.Distance.segments + playerHeight / 2

    ScrollView {
      // Lazy, because a Transcript may run to hours. All of it in one, so that a Segment
      // can be scrolled to that was never in view.
      LazyVStack(alignment: .leading, spacing: Theme.Distance.segments) {
        Group {
          heading
            // Here and not around all of it: scrolling to an edge goes to what is inside the
            // margins of a scroll target, and would leave the page off its place.
            .padding(.top, Theme.Distance.close)
            .onGeometryChange(for: CGFloat.self) { geometry in
              geometry.size.height
            } action: { height in
              headingHeight = height
            }
          player
            .onGeometryChange(for: CGFloat.self) { geometry in
              geometry.size.height
            } action: { height in
              playerHeight = height
            }
          underHeading
          Divider()
            .overlay(Theme.line)
          content
        }
        .padding(.horizontal, Theme.Distance.pageMargin)
      }
      .scrollTargetLayout()
      .padding(.bottom, Theme.Distance.close)
    }
    .scrollPosition($position)
    .onScrollGeometryChange(for: Bool.self) { geometry in
      geometry.contentOffset.y + geometry.contentInsets.top > nameEnd
    } action: { _, isGone in
      isNameGone = isGone
    }
    .onScrollGeometryChange(for: Bool.self) { geometry in
      geometry.contentOffset.y + geometry.contentInsets.top > playerMiddle
    } action: { _, isGone in
      isPlayerGone = isGone
    }
    // Over the text, so that it does not move when the button comes and goes, but
    // with room below the last line, so that every line can be scrolled clear of it.
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if let followAlong {
        Button(action: followAlong) {
          Label("Follow Along", systemImage: "waveform")
            .font(Theme.Style.entryName)
        }
        .buttonStyle(ProminentButtonStyle())
        .buttonBorderShape(.capsule)
        .accessibilityHint("Goes to the line being heard and keeps it in view")
        // Large enough, and beyond it there would be little left of the text.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.vertical, Theme.Distance.close)
      }
    }
    .playingAtBottom(
      besides: OwnPlayer(recording: player.recording, isInView: !isPlayerGone) {
        leaveText()
        position.scrollTo(edge: .top)
      }
    )
    .navigationTitle(isNameGone ? name : pageTitle)
    .navigationSubtitle(isNameGone && !drawsBar ? subtitle : "")
    .toolbar {
      if isNameGone, drawsBar {
        ToolbarItem(placement: .principal) {
          VStack(spacing: 0) {
            Text(name)
              .font(Theme.Style.barName)
              .foregroundStyle(Theme.ink)
            Text(subtitle)
              .font(Theme.Style.barDetail)
              .foregroundStyle(Theme.ink2)
              .layoutPriority(1)
          }
          .lineLimit(1)
          .dynamicTypeSize(...DynamicTypeSize.xLarge)
          .accessibilityElement(children: .combine)
        }
      }
    }
  }

  /// Whether the name and what is below it are drawn here in the bar, whose own second line
  /// grows with the text until it is larger than the name and lies on the page.
  private var drawsBar: Bool { !subtitle.isEmpty && typeSize.isAccessibilitySize }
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
          title(opensMenu: true)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
      } else {
        title(opensMenu: false)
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

  /// Write the name, with the mark of a menu right behind its last word if it opens one.
  private func title(opensMenu: Bool) -> some View {
    let mark = Text(Image(systemName: "chevron.down"))
      .font(Theme.Style.small)
      .foregroundStyle(Theme.faint)
    // The space does not break, for the mark not to stand on a line of its own.
    return (opensMenu ? Text("\(isolated(name))\u{00a0}\(mark)") : Text(name))
      .font(Theme.Style.openName)
      .foregroundStyle(Theme.ink)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityLabel(name)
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
            .labelStyle(CloseLabelStyle())
        } else {
          TagLine(tags: tags, wraps: true)
        }
      }
      .contentShape(.rect)
    }
    .font(Theme.Style.detail)
    .buttonStyle(.borderless)
  }
}
