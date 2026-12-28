import SwiftUI
import TamlilCore

/// Offer the field to type in, the count of Matches, and the ways to step
/// through them and to close the search, on glass at the bottom of the page.
///
/// It is not the system's search field, which has no room for a count and arrows, nor
/// is it in the system's bottom bar, which stays behind the keyboard.
struct TranscriptSearchBar: View {
  @Binding var search: TranscriptSearch

  /// Whether the person is typing in the field.
  let isTyping: FocusState<Bool>.Binding

  /// Called when the person asks for the next Match, with 1, or for the
  /// previous one, with -1.
  let move: (Int) -> Void

  let close: () -> Void

  @Environment(\.dynamicTypeSize) private var typeSize

  /// Whether the field has a line to itself. In larger text the count and the buttons
  /// would leave no room to type beside them.
  private var isStacked: Bool { typeSize >= .xLarge }

  var body: some View {
    // One layout or the other around the same field, which so keeps its focus.
    let layout =
      isStacked
      ? AnyLayout(VStackLayout(spacing: Theme.Distance.controls))
      : AnyLayout(HStackLayout(spacing: Theme.Distance.controls))
    layout {
      field
      HStack(spacing: Theme.Distance.controls) {
        if isStacked {
          if let summary = search.summary {
            count(summary)
              .minimumScaleFactor(0.5)
              .padding(.horizontal, Theme.Distance.chipInset)
              .frame(minHeight: Theme.Distance.bottomControl)
              .glassEffect(.regular, in: .capsule)
          }
          Spacer(minLength: 0)
        }
        HStack(spacing: 0) {
          button("Previous Match", symbol: "chevron.up") { move(-1) }
            .disabled(!search.hasMatches)
          button("Next Match", symbol: "chevron.down") { move(1) }
            .disabled(!search.hasMatches)
        }
        .glassEffect(.regular.interactive(), in: .capsule)
        button("Close Search", symbol: "xmark", action: close)
          .glassEffect(.regular.interactive(), in: .capsule)
      }
    }
    .padding(.horizontal, Theme.Distance.inset)
    .padding(.vertical, Theme.Distance.close)
    // The text would show in the gaps between two lines of glass, and be taken for part
    // of them.
    .background(isStacked ? Theme.paper : Color.clear)
  }

  /// What is typed, with the count at its end if there is room for both.
  private var field: some View {
    HStack(spacing: Theme.Distance.close) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(Theme.ink2)
        .accessibilityHidden(true)
      // The prompt is short enough for the field, and VoiceOver reads the title.
      TextField(
        "Search in Transcript", text: $search.typed,
        prompt: Text("Search").foregroundStyle(Theme.ink2)
      )
      .textFieldStyle(.plain)
      .foregroundStyle(Theme.ink)
      .autocorrectionDisabled()
      .submitLabel(.search)
      .focused(isTyping)
      .onAppear {
        // One that comes with its words is there to be read, not typed in.
        if search.typed.isEmpty { isTyping.wrappedValue = true }
      }
      if !isStacked, let summary = search.summary {
        count(summary)
          .fixedSize()
      }
    }
    .padding(.horizontal, Theme.Distance.chipInset)
    .padding(.vertical, Theme.Distance.chipPadding)
    .frame(minHeight: Theme.Distance.bottomControl)
    // All of it leads to the text, which is lower than the glass around it.
    .contentShape(.capsule)
    .onTapGesture { isTyping.wrappedValue = true }
    .glassEffect(.regular, in: .capsule)
  }

  private func count(_ summary: String) -> some View {
    Text(summary)
      .font(Theme.Style.count)
      .foregroundStyle(Theme.ink2)
      .lineLimit(1)
  }

  /// Make a button that is a symbol alone. Like those of the system's bars, it stops
  /// growing with the text and shows itself large when held instead.
  private func button(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .labelStyle(.iconOnly)
        .imageScale(.large)
        .frame(
          minWidth: Theme.Distance.bottomControl, minHeight: Theme.Distance.bottomControl
        )
        .contentShape(.rect)
    }
    .buttonStyle(.borderless)
    .accessibilityShowsLargeContentViewer()
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }
}
