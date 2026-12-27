import SwiftUI

/// Something the person has to be told, which stays at the top of the screen until
/// they dismiss it or it is no longer so.
///
/// It is neither an alert, because one cannot appear while the screen is presenting
/// something else, such as a files picker on its way out, nor a toast, because a
/// refusal that goes unseen looks like a Recording that was lost.
struct NoticeContent: Identifiable {
  enum Kind {
    /// Something could not be done.
    case problem
    /// Something is still going on.
    case underway
  }

  /// A way of acting on it.
  struct Action {
    let title: String
    let perform: () -> Void
  }

  /// The same for as long as it is the same notice, which is announced once.
  let id: String

  let text: String
  var kind = Kind.problem
  var action: Action?

  /// Called when the person dismisses it, or `nil` for one that goes away by itself.
  var dismiss: (() -> Void)?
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

extension View {
  /// Show the notices of every screen at the top of this one, below its bar, and
  /// after them `own`, which are of this screen alone.
  ///
  /// `isOnRaised` says that the screen has the background of a sheet, from which the
  /// usual box of a notice would not stand out.
  func noticesAtTop(_ own: [NoticeContent] = [], isOnRaised: Bool = false) -> some View {
    modifier(NoticesAtTop(own: own, isOnRaised: isOnRaised))
  }

  /// Have VoiceOver read each of `notices` when it appears.
  ///
  /// Apart from showing them, because several screens may show the same one.
  func announcing(_ notices: [NoticeContent]) -> some View {
    modifier(NoticeAnnouncer(notices: notices))
  }
}

private struct NoticesAtTop: ViewModifier {
  let own: [NoticeContent]
  let isOnRaised: Bool

  @Environment(\.notices) private var shared

  func body(content: Content) -> some View {
    let notices = shared + own
    content.safeAreaInset(edge: .top, spacing: 0) {
      if !notices.isEmpty {
        VStack(spacing: Theme.Distance.close) {
          ForEach(notices) { notice in
            NoticeBox(notice: notice, fill: isOnRaised ? Theme.cell : Theme.raised)
          }
        }
        .padding(.horizontal, Theme.Distance.pageMargin)
        .padding(.vertical, Theme.Distance.close)
        // What is scrolled goes under it.
        .background(isOnRaised ? Theme.raised : Theme.paper)
      }
    }
  }
}

/// Show one notice in a box, with what can be done about it below what it says, so
/// that neither is squeezed when the text is large.
private struct NoticeBox: View {
  let notice: NoticeContent
  let fill: Color

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.besideText) {
        icon
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Theme.Distance.close) {
          Text(notice.text)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
          if let action = notice.action {
            Button(action.title, action: action.perform)
          }
        }
      }
      .padding(Theme.Distance.noticeInset)
      .frame(maxWidth: .infinity, alignment: .leading)
      if let dismiss = notice.dismiss {
        Button(action: dismiss) {
          Label("Dismiss", systemImage: "xmark")
            .labelStyle(.iconOnly)
            .frame(
              minWidth: Theme.Distance.touchTarget, minHeight: Theme.Distance.touchTarget
            )
            .contentShape(.rect)
        }
      }
    }
    .font(Theme.Style.notice)
    .multilineTextAlignment(.leading)
    .buttonStyle(.borderless)
    .background(fill, in: .rect(cornerRadius: Theme.Corner.notice))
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
