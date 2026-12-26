import SwiftUI
import TamlilCore

/// Show the text of a Transcription while it is being recognized, keeping
/// its latest line in view until the person scrolls back.
struct LiveTextView: View {
  let text: LiveText

  /// Whether each line starts with its time, as it will in the Transcript.
  let includesTimestamps: Bool

  @State private var position = ScrollPosition(edge: .bottom)

  /// Whether the view moves along with new text. Scrolling back stops it,
  /// and returning to the end resumes it.
  @State private var isFollowing = true

  var body: some View {
    ScrollView {
      // Lazy, and one view per line, because the text is updated many times
      // a second and may run to hours: only the lines in view are laid out.
      LazyVStack(alignment: .leading, spacing: 0) {
        // Segments are only ever added at the end, so an index stands for
        // the same Segment throughout.
        ForEach(text.segments.indices, id: \.self) { index in
          line(text.segments[index])
            .foregroundStyle(Theme.ink)
        }
        if let unfinished = text.unfinished {
          line(unfinished)
            .foregroundStyle(Theme.ink3)
        }
      }
    }
    // The text is Hebrew, so it starts at the right edge whatever the
    // language of the interface around it.
    .environment(\.layoutDirection, .rightToLeft)
    .scrollPosition($position)
    .onChange(of: text) {
      if isFollowing { position.scrollTo(edge: .bottom) }
    }
    .onScrollPhaseChange { _, phase, context in
      if phase == .interacting {
        isFollowing = false
      } else if phase == .idle, context.geometry.isAtEnd {
        // Reached by a drag so short that it never left the end.
        isFollowing = true
      }
    }
    // Noticed on the way and not only at rest, because by the time the
    // scrolling settles new text may have moved the end further down.
    .onScrollGeometryChange(for: Bool.self) { geometry in
      geometry.isAtEnd
    } action: { _, isAtEnd in
      if isAtEnd { isFollowing = true }
    }
  }

  /// Show one Segment as the finished Transcript will.
  private func line(_ segment: Segment) -> some View {
    Text(
      AttributedString(time: segment.prefix(includingTimestamp: includesTimestamps))
        + AttributedString(segment.text)
    )
    .font(Theme.Style.transcript)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

extension ScrollGeometry {
  /// Whether the end of the content is in view, give or take a line.
  fileprivate var isAtEnd: Bool {
    visibleRect.maxY >= contentSize.height - 20
  }
}

#Preview {
  LiveTextView(
    text: LiveText(
      segments: [Segment(start: 0.5, end: 2, text: "בוקר טוב")],
      unfinished: Segment(start: 4, end: 5, text: "מה")),
    includesTimestamps: true)
}
