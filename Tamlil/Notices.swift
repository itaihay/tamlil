import SwiftUI
import TamlilCore
import TamlilEngine

/// Something the person has to be told, which stays at the top of the screen until
/// they dismiss it or it is no longer so.
///
/// It is neither an alert, because one cannot appear while the screen is presenting
/// something else, such as a files picker on its way out, nor a toast, because a
/// failure that goes unseen looks like a Recording that was lost.
struct NoticeContent: Identifiable {
  enum Kind {
    /// Something could not be done.
    case problem
    /// Something is still going on.
    case underway
  }

  /// What the person can do about it.
  struct Remedy {
    let title: String
    let perform: () -> Void
  }

  /// The same for as long as it is the same notice, which is announced once.
  let id: String

  let text: String
  var kind = Kind.problem
  var remedy: Remedy?

  /// Called when the person dismisses it, or `nil` for one that goes away by itself.
  var dismiss: (() -> Void)?
}

/// Something the person has to be told about a file they added or shared, about Recordings and
/// Folders they wanted to save, delete or move, or about a Tag they wanted to change.
struct Notice: Identifiable {
  let id = UUID()

  /// The name of the file or, if there is none, of the Entry, Folder or Tag.
  /// It is empty when several things are concerned.
  let name: String

  let reason: NoticeReason

  /// Say it, with a way to the Entry that already holds the file if it is about one, for which
  /// `jump` shows that in its list. Only a file that was added can lead to such a notice.
  @MainActor func content(
    in library: Library<SpeechModel>, jump: ((Entry.ID) -> Void)? = nil,
    dismiss: @escaping () -> Void
  ) -> NoticeContent {
    let entryName = reason.entry.flatMap { id in library.entries.first { $0.id == id }?.name }
    var remedy: NoticeContent.Remedy?
    if let jump, case .alreadySaved(let existing) = reason {
      remedy = NoticeContent.Remedy(title: "Jump to Entry") {
        dismiss()
        jump(existing)
      }
    }
    return NoticeContent(
      id: id.uuidString, text: reason.text(about: name, entryName: entryName), remedy: remedy,
      dismiss: dismiss)
  }
}

/// The notices that matter whatever screen is open.
private struct NoticesKey: EnvironmentKey {
  static var defaultValue: [NoticeContent] { [] }
}

extension EnvironmentValues {
  /// The notices that every screen shows at its top, with `noticesAtTop()`.
  var notices: [NoticeContent] {
    get { self[NoticesKey.self] }
    set { self[NoticesKey.self] = newValue }
  }
}

/// Show the notices of every screen, and after them `own`, as the first rows of a plain list.
/// They scroll with it, so however long one is, everything else can be reached.
struct NoticeRows: View {
  let own: [NoticeContent]

  @Environment(\.notices) private var shared

  var body: some View {
    ForEach(shared + own) { notice in
      NoticeBox(notice: notice, fill: Theme.raised)
        .listRowInsets(
          EdgeInsets(
            top: Theme.Distance.rowLines, leading: Theme.Distance.pageMargin,
            bottom: Theme.Distance.rowLines, trailing: Theme.Distance.pageMargin)
        )
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.paper)
    }
  }
}

extension View {
  /// Show the notices of every screen at the top of this one, below its bar.
  ///
  /// `isOnRaised` says that the screen has the background of a sheet, from which the
  /// usual box of a notice would not stand out. A plain list has `NoticeRows` instead.
  func noticesAtTop(isOnRaised: Bool = false) -> some View {
    modifier(NoticesAtTop(isOnRaised: isOnRaised))
  }

  /// Have VoiceOver read each of `notices` when it appears.
  ///
  /// Apart from showing them, because several screens may show the same one.
  func announcing(_ notices: [NoticeContent]) -> some View {
    modifier(NoticeAnnouncer(notices: notices))
  }
}

private struct NoticesAtTop: ViewModifier {
  let isOnRaised: Bool

  @Environment(\.notices) private var notices

  /// How high the notices are, and the page they are on.
  @State private var height: CGFloat = 0
  @State private var pageHeight: CGFloat = 0

  func body(content: Content) -> some View {
    let limit = pageHeight * Theme.noticesShare
    content
      .safeAreaInset(edge: .top, spacing: 0) {
        if !notices.isEmpty {
          Group {
            // In the largest text one alone may be higher than the screen.
            if limit > 0, height > limit {
              ScrollView { boxes }
                .scrollIndicatorsFlash(onAppear: true)
                .frame(height: limit)
            } else {
              boxes
            }
          }
          // What is scrolled goes under it.
          .background(isOnRaised ? Theme.raised : Theme.paper)
        }
      }
      .onGeometryChange(for: CGFloat.self) { geometry in
        geometry.size.height
      } action: { height in
        pageHeight = height
      }
  }

  private var boxes: some View {
    VStack(spacing: Theme.Distance.close) {
      ForEach(notices) { notice in
        NoticeBox(notice: notice, fill: isOnRaised ? Theme.cell : Theme.raised)
      }
    }
    .padding(.horizontal, Theme.Distance.pageMargin)
    .padding(.vertical, Theme.Distance.close)
    .fixedSize(horizontal: false, vertical: true)
    .onGeometryChange(for: CGFloat.self) { geometry in
      geometry.size.height
    } action: { height in
      self.height = height
    }
  }
}

/// Show one notice in a box, with what can be done about it below what it says, so
/// that neither is squeezed when the text is large.
private struct NoticeBox: View {
  let notice: NoticeContent
  let fill: Color

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        // The words have the whole width, or many would be broken in two.
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 0) {
            icon
              .accessibilityHidden(true)
            Spacer(minLength: 0)
            dismissButton
          }
          words
            // What it says comes before the button that takes it away.
            .accessibilitySortPriority(1)
        }
        .padding(Theme.Distance.noticeInset)
      } else {
        // The mark that dismisses it is on the first line, like the symbol at the start.
        HStack(alignment: .firstTextBaseline, spacing: 0) {
          HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.besideText) {
            icon
              .accessibilityHidden(true)
            words
          }
          .padding(Theme.Distance.noticeInset)
          .frame(maxWidth: .infinity, alignment: .leading)
          dismissButton
        }
      }
    }
    .font(Theme.Style.notice)
    .multilineTextAlignment(.leading)
    .buttonStyle(.borderless)
    .background(fill, in: .rect(cornerRadius: Theme.Corner.notice))
  }

  /// What it says, and below that what can be done about it.
  private var words: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.close) {
      Text(notice.text)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
      if let remedy = notice.remedy {
        Button(remedy.title, action: remedy.perform)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var dismissButton: some View {
    if let dismiss = notice.dismiss {
      Button(action: dismiss) {
        Label("Dismiss", systemImage: "xmark")
          .labelStyle(.iconOnly)
          .frame(minWidth: Theme.Distance.touchTarget, minHeight: Theme.Distance.touchTarget)
          .contentShape(.rect)
      }
    }
  }

  @ViewBuilder private var icon: some View {
    switch notice.kind {
    case .problem:
      Image(systemName: "exclamationmark.circle")
        .foregroundStyle(Theme.warning)
    case .underway:
      Image(systemName: "hourglass")
        .foregroundStyle(Theme.ink2)
    }
  }
}

private struct NoticeAnnouncer: ViewModifier {
  let notices: [NoticeContent]

  /// The notices that were there when it last looked.
  @State private var known: Set<String> = []

  func body(content: Content) -> some View {
    content.onChange(of: notices.map(\.id), initial: true) {
      let new = notices.filter { !known.contains($0.id) }
      known = Set(notices.map(\.id))
      guard !new.isEmpty else { return }
      var announcement = AttributedString(new.map(\.text).joined(separator: " "))
      // Otherwise lost to what VoiceOver says of a screen that opens or closes at
      // the same time.
      announcement.accessibilitySpeechAnnouncementPriority = .high
      AccessibilityNotification.Announcement(announcement).post()
    }
  }
}
