import SwiftUI

/// Welcome a person whose Library is empty: what Tamlil does, and the ways to bring a
/// Recording in. Adding a file has the one large button besides its row.
///
/// It is a list, so that all but that button scrolls when the text is large.
struct WelcomePage<Controls: View>: View {
  /// What the person has to be told here, besides what every screen tells them.
  let notices: [NoticeContent]

  /// Whether a file can be added now, which it cannot while the last one is looked up.
  let canAddFile: Bool

  let addFile: () -> Void

  /// What is shown above the large button.
  @ViewBuilder let controls: Controls

  var body: some View {
    List {
      NoticeRows(own: notices)
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        Text("No recordings yet")
          .font(Theme.Style.emptyTitle)
          .foregroundStyle(Theme.ink)
          .accessibilityAddTraits(.isHeader)
        // Said of Tamlil and not of the Recordings, since the phone's own backup may
        // take the Library elsewhere, and so may the person.
        Text(
          "Hebrew recordings become text you can read, search and share. Tamlil does all of it "
            + "on this phone and sends nothing to a server."
        )
        .font(Theme.Style.body)
        .foregroundStyle(Theme.ink2)
      }
      .onPage()
      .listRowSeparator(.hidden)
      .listRowBackground(Theme.paper)
      // Not the header of a section, which would stay above the rows as they scroll
      // and leave them little room when the text is large.
      Text("Three ways to bring a recording in")
        .font(Theme.Style.small)
        .foregroundStyle(Theme.ink2)
        .accessibilityAddTraits(.isHeader)
        .onPage()
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.paper)
      Button(action: addFile) {
        WayInLabel(
          title: "Add a file", detail: "m4a, mp3 or wav from Files", symbol: "waveform.badge.plus")
      }
      .disabled(!canAddFile)
      .onPage()
      .listRowSeparator(.hidden, edges: .top)
      .listRowBackground(Theme.paper)
      NavigationLink(value: OpenPage.guide(.share)) {
        WayInLabel(
          title: "Share to Tamlil", detail: "From Voice Memos, Mail or any app",
          symbol: "square.and.arrow.up")
      }
      .navigationLinkIndicatorVisibility(.hidden)
      .onPage()
      .listRowBackground(Theme.paper)
      NavigationLink(value: OpenPage.guide(.shortcuts)) {
        WayInLabel(
          title: "Use it in Shortcuts", detail: "The Transcribe Recording action",
          symbol: "square.stack.3d.up")
      }
      .navigationLinkIndicatorVisibility(.hidden)
      .onPage()
      .listRowSeparator(.hidden, edges: .bottom)
      .listRowBackground(Theme.paper)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Theme.paper)
    .playingAtBottom()
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: 0) {
        controls
        WideButton(title: "Add File", symbol: "plus", action: addFile)
          .disabled(!canAddFile)
          .padding(Theme.Distance.inset)
      }
      .background(Theme.paper)
    }
  }
}

/// Show one way to bring a Recording in, as a row of the welcome.
private struct WayInLabel: View {
  let title: String
  let detail: String
  let symbol: String

  var body: some View {
    HStack(spacing: Theme.Distance.besideText) {
      Label {
        VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
          Text(title)
            .font(Theme.Style.body)
            .foregroundStyle(Theme.ink)
          Text(detail)
            .font(Theme.Style.small)
            .foregroundStyle(Theme.ink3)
        }
        .multilineTextAlignment(.leading)
      } icon: {
        Image(systemName: symbol)
          .foregroundStyle(Theme.blue)
      }
      .labelStyle(RowLabelStyle())
      .frame(maxWidth: .infinity, alignment: .leading)
      // Drawn here and not by the list, which gives none to a button.
      Image(systemName: "chevron.forward")
        .font(Theme.Style.small)
        .foregroundStyle(Theme.faint)
        .accessibilityHidden(true)
    }
    .contentShape(.rect)
  }
}

/// The main button of a page, as wide as the page.
struct WideButton: View {
  let title: String

  /// The symbol before the title, if it helps to have one.
  var symbol: String?

  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Group {
        if let symbol {
          Label(title, systemImage: symbol)
        } else {
          Text(title)
        }
      }
      .font(Theme.Style.entryName)
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(ProminentButtonStyle())
    .buttonBorderShape(.capsule)
    .controlSize(.large)
  }
}

/// A way to bring a Recording in that begins in another app, and so has to be
/// explained.
enum Guide: Hashable {
  case share
  case shortcuts

  fileprivate var title: String {
    switch self {
    case .share: "Share to Tamlil"
    case .shortcuts: "Use It in Shortcuts"
    }
  }

  /// What to do, one step after another.
  fileprivate var steps: [String] {
    switch self {
    case .share:
      [
        "Open a recording in Voice Memos, Files, Mail or another app.",
        "Tap Share, then choose Tamlil.",
        "Tamlil opens and starts to transcribe it.",
        "Once that is done, tap Save to Library to keep the recording and its text.",
      ]
    case .shortcuts:
      [
        "In the Shortcuts app, open a shortcut or make a new one.",
        "Add Tamlil's action, Transcribe Recording.",
        "Give it a recording, such as a file. It hands the text to the next step.",
      ]
    }
  }

  /// What else there is to know.
  fileprivate var note: String {
    switch self {
    case .share: "If you don't save it, Tamlil keeps neither the recording nor its text."
    case .shortcuts: "What a shortcut transcribes is not saved in the Library."
    }
  }
}

/// Explain one way to bring a Recording in.
struct GuideScreen: View {
  let guide: Guide

  @Environment(\.openURL) private var openURL

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Distance.parts) {
        ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
          HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.besideText) {
            Text(index + 1, format: .number)
              .font(Theme.Style.entryName)
              .foregroundStyle(Theme.ink2)
            Text(step)
              .font(Theme.Style.body)
              .foregroundStyle(Theme.ink)
          }
          .accessibilityElement(children: .combine)
        }
        Text(guide.note)
          .font(Theme.Style.small)
          .foregroundStyle(Theme.ink2)
      }
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Theme.Distance.pageMargin)
    }
    .background(Theme.paper)
    .noticesAtTop()
    .playingAtBottom()
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if guide == .shortcuts {
        WideButton(title: "Open Shortcuts", symbol: "arrow.up.right.square") {
          openURL(AboutScreen.shortcuts)
        }
        .padding(Theme.Distance.inset)
        .background(Theme.paper)
      }
    }
    .navigationTitle(guide.title)
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// Say that there is nothing to list, and what to do next.
///
/// In place of the system's page for this, which does not scroll and so is cut off when
/// the text is large or the keyboard is up. This one is part of what scrolls: a page, or a
/// list with `asRow()`. It has no margins at its sides, since a page has its own and in the
/// largest text a word such as "Transcription" takes all the width there is.
struct EmptyPage: View {
  let title: String
  let symbol: String
  let advice: String

  /// The colour of the symbol, for a page that tells of something gone wrong.
  var symbolColor = Theme.ink2

  var body: some View {
    VStack(spacing: Theme.Distance.besideText) {
      Image(systemName: symbol)
        .font(Theme.Style.emptySymbol)
        .foregroundStyle(symbolColor)
        .accessibilityHidden(true)
      Text(title)
        .font(Theme.Style.emptyTitle)
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
      Text(advice)
        .font(Theme.Style.body)
        .foregroundStyle(Theme.ink2)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.vertical, Theme.Distance.pageMargin)
  }

  /// Show it as the one row of a list, below what else is at the top of that.
  func asRow() -> some View {
    padding(.horizontal, Theme.Distance.pageMargin)
      .padding(.top, Theme.Distance.aboveEmptyPage)
      .listRowInsets(EdgeInsets())
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
  }
}
