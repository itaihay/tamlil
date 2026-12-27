import SwiftUI
import TamlilCore

/// Set the text of a Transcription that is running as the finished Transcript will be,
/// with the line still being spoken dimmed. It goes into the lazy stack of a page.
struct LiveParagraphs: View {
  let text: LiveText

  /// Whether each Segment has its time beside it, as it will in the Transcript.
  let includesTimestamps: Bool

  var body: some View {
    // Segments are only ever added at the end, so an index stands for
    // the same Segment throughout.
    ForEach(text.segments.indices, id: \.self) { index in
      paragraph(text.segments[index])
    }
    if let unfinished = text.unfinished {
      paragraph(unfinished, isUnfinished: true)
    }
  }

  private func paragraph(_ segment: Segment, isUnfinished: Bool = false) -> some View {
    SegmentParagraph(
      text: segment.text, time: includesTimestamps ? segment.startText : nil,
      latestTime: (text.unfinished ?? text.segments.last)?.startText, isUnfinished: isUnfinished)
  }
}

/// Hold where the person is in a text that is being recognized, for the finished
/// Transcript to open there. The heading above the two is not equally high, so a distance
/// would not do.
struct ReadingPlace: Equatable {
  /// Whether the page moves along with new text. Scrolling back stops it,
  /// and returning to the end resumes it.
  var isFollowing = false

  /// The first Segment in view, by its index, once one is known.
  var firstSegment: Int?

  /// Scroll `position` to this place, or leave it at the top of the page if no more than
  /// the beginning has been reached.
  func show(in position: inout ScrollPosition) {
    if isFollowing {
      position.scrollTo(edge: .bottom)
    } else if let firstSegment, firstSegment > 0 {
      position.scrollTo(id: firstSegment, anchor: .top)
    }
  }
}

extension View {
  /// Keep the end of `text` in view as it grows, until the person scrolls back, and
  /// again once they return to the end. This is for the one scroll view in here, which
  /// scrolls by `position`. Without a `text` nothing moves.
  func following(
    _ text: (some Equatable)?, position: Binding<ScrollPosition>, place: Binding<ReadingPlace>
  ) -> some View {
    modifier(Following(text: text, position: position, place: place))
  }
}

private struct Following<Value: Equatable>: ViewModifier {
  let text: Value?
  @Binding var position: ScrollPosition
  @Binding var place: ReadingPlace

  func body(content: Content) -> some View {
    content
      .onChange(of: text) {
        if text != nil, place.isFollowing { position.scrollTo(edge: .bottom) }
      }
      .onScrollPhaseChange { _, phase, context in
        // The second is what a tap on the status bar does. What follows the text here jumps.
        if phase == .interacting || phase == .animating {
          place.isFollowing = false
        } else if phase == .idle, context.geometry.isAtEnd {
          // Reached by a drag so short that it never left the end.
          place.isFollowing = true
        }
      }
      // Noticed on the way and not only at rest, because by the time the
      // scrolling settles new text may have moved the end further down.
      .onScrollGeometryChange(for: Bool.self) { geometry in
        geometry.isAtEnd
      } action: { _, isAtEnd in
        if isAtEnd { place.isFollowing = true }
      }
  }
}

extension ScrollGeometry {
  /// Whether the end of the content is in view, give or take a line.
  fileprivate var isAtEnd: Bool {
    visibleRect.maxY >= contentSize.height - Theme.Distance.nearEnd
  }
}
