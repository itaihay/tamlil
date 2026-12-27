import SwiftUI
import TamlilCore
import UIKit

/// How Tamlil looks: every colour, text style, corner and distance, named by the
/// part it plays.
///
/// Screens take all of them from here and name none of their own. What a role
/// lacks is added here, with a word on what it is for.
///
/// Two colours carry the look. **Blue is what can be tapped. Violet is what was
/// said**: a Transcription that is running, a Match, and a Recording that is not
/// saved yet. Nothing else is violet. Both are flat: Tamlil draws no gradient, glow
/// or shadow, and leaves glass to the system's bars. The one exception is the search in a
/// Transcript, `TranscriptSearchBar`: it floats over the text in the place of the system's
/// bar and has to look like it, and the system has no such bar that moves up with the
/// keyboard.
///
/// Text and what it stands on go together. Which pairs can be read is checked by
/// `PaletteTests`, so a screen that needs another pair adds it there first.
enum Theme {
  // MARK: Backgrounds

  /// The page: the Library, an open Entry, a shared Recording.
  static let paper = Color(Palette.paper)

  /// What is set off from the page: the background of a sheet and of the About page,
  /// and the box of a notice.
  static let raised = Color(Palette.raised)

  /// The cells of a grouped list that stands on `raised`. See `sheetCells()`.
  static let cell = Color(Palette.cell)

  /// What is filled without being a colour: a Tag that is not picked, the bar of what is
  /// playing, the track of a progress bar.
  static let fill = Color(Palette.fill)

  // MARK: Lines and marks

  /// Lines between rows and parts of a page.
  static let line = Color(Palette.line)

  /// Lines between `cell`s, where `line` cannot be seen in the dark.
  static let cellLine = Color(Palette.cellLine)

  /// Marks that say nothing by themselves, such as chevrons and the circle of a row
  /// that is not selected, and the text of a button that is disabled. Too faint for
  /// any other text.
  static let faint = Color(Palette.faint)

  // MARK: Text

  /// Names, body text and the Transcript. It can stand on every background, on both
  /// washes and on a Match.
  static let ink = Color(Palette.ink)

  /// What is said about a name: an opening line, details under a heading, Tags,
  /// section headers and footers, Waiting, placeholders. Not for a wash.
  static let ink2 = Color(Palette.ink2)

  /// The quietest text: a date and length in a row, the time of a Segment that cannot be
  /// played from yet, the live line that is still being spoken. Only for `paper` and
  /// `raised`.
  static let ink3 = Color(Palette.ink3)

  /// What would be `ink2` or `ink3`, on `blueWash` or `violetWash`.
  static let inkOnWash = Color(Palette.inkOnWash)

  // MARK: Blue, what can be tapped

  /// The app's tint: the text and the symbol of whatever can be tapped, and a
  /// Folder's symbol.
  ///
  /// The system's controls take it by themselves, from `AccentColor` in
  /// `Assets.xcassets`. Name it only where something is not a control's own.
  static let blue = Color(Palette.blue)

  /// What is filled with blue: the main button of a screen, for which there is
  /// `ProminentButtonStyle`, the play button of the player, and a picked Tag. With
  /// `onBlue` on it.
  static let blueFill = Color(Palette.blueFill)

  /// Text and symbols on `blueFill`. Dark in the dark, where the system would write
  /// in white that cannot be read.
  static let onBlue = Color(Palette.onBlue)

  /// Behind a row that is selected or was just jumped to, and behind the Segment
  /// being played.
  static let blueWash = Color(Palette.blueWash)

  // MARK: Violet, what was said

  /// Text about a running Transcription or Summary, such as how far it is, and "Not
  /// saved".
  static let violet = Color(Palette.violet)

  /// The bar or line that shows how far a Transcription or a Summary is.
  static let violetFill = Color(Palette.violetFill)

  /// The band behind the Entry whose Transcription is running.
  static let violetWash = Color(Palette.violetWash)

  /// Behind every Match but the current one. Its text stays `ink`.
  static let match = Color(Palette.match)

  /// Behind the current Match. Its text is `onCurrentMatch`, so that the two kinds
  /// differ by more than a shade.
  static let currentMatch = Color(Palette.violetFill)

  /// The text of the current Match.
  static let onCurrentMatch = Color(Palette.onViolet)

  // MARK: Warning and danger

  /// What went wrong, with a word and never alone: Failed, Cancelled, Interrupted, a
  /// notice.
  static let warning = Color(Palette.warning)

  /// The text and the symbol of what deletes or cancels something.
  static let danger = Color(Palette.danger)

  /// Behind the Delete that a swipe uncovers, on which the system writes in white.
  static let dangerFill = Color(Palette.dangerFill)

  // MARK: The colours of text that UIKit draws

  /// The same colours for a Transcript, whose text UIKit draws.
  enum Drawn {
    static let ink = UIColor(Palette.ink)
    static let unfinished = UIColor(Palette.unfinished)
    static let blueWash = UIColor(Palette.blueWash)
    static let match = UIColor(Palette.match)
    static let currentMatch = UIColor(Palette.violetFill)
    static let onCurrentMatch = UIColor(Palette.onViolet)
  }

  // MARK: Text styles

  /// The text styles, all growing with the phone's text size. Text without one of them
  /// is `body`.
  ///
  /// They are the system's font, except for what was said, which is set in Frank Ruhl
  /// Libre, the face of Hebrew books and newspapers: speech becomes a text, and looks
  /// like one. It is in `Fonts`, under its Open Font License, and `Info.plist` names it.
  enum Style {
    /// The PostScript name of that face. With another, the system would use its own font
    /// and say nothing, which `TranscriptFaceTests` guards against.
    static let transcriptFace = "FrankRuhlLibre-Regular"

    /// The name of an open Recording, and "Tamlil" on the About page.
    static let openName = Font.title.bold()

    /// The heading of a page that has nothing to list or could not go on.
    static let emptyTitle = Font.title2.bold()

    /// The symbol above that heading.
    static let emptySymbol = Font.largeTitle

    /// The name of an Entry in a list, "Transcribing…", and the text of a wide
    /// button.
    static let entryName = Font.headline

    /// How far a Transcription is, beside "Transcribing…" on its page, with digits that keep
    /// their place.
    static let progress = Font.headline.monospacedDigit()

    /// What the system's bar at the bottom offers in words.
    static let barButton = Font.body

    /// The name of an open Recording in the bar at the top, and below it what has to stay in
    /// sight, such as how far its Transcription is.
    static let barName = Font.headline
    static let barDetail = Font.caption.weight(.semibold).monospacedDigit()

    /// The name of a Folder in a list.
    static let folderName = Font.body

    /// Sentences and settings.
    static let body = Font.body

    /// A Transcript, also while it is being recognized, in the size the person chose
    /// for all of them, on top of `typeSize`, which is the phone's.
    ///
    /// It is a font of UIKit, which draws the Transcript, and makes it bold only if told to:
    /// `isBold` says whether the phone is set to Bold Text.
    @MainActor static func transcript(
      _ size: TextSize, at typeSize: DynamicTypeSize, isBold: Bool = false
    ) -> UIFont {
      let points = CGFloat(20 * size.scale)
      var face = UIFont(name: transcriptFace, size: points) ?? UIFont.systemFont(ofSize: points)
      if isBold, let bold = face.fontDescriptor.withSymbolicTraits(.traitBold) {
        face = UIFont(descriptor: bold, size: points)
      }
      let traits = UITraitCollection {
        $0.preferredContentSizeCategory = UIContentSizeCategory(typeSize)
      }
      return UIFontMetrics(forTextStyle: .body).scaledFont(for: face, compatibleWith: traits)
    }

    /// The line of a Transcript in which a search found the words.
    static let foundLine = Font.custom(transcriptFace, size: 17, relativeTo: .callout)

    /// What a notice says.
    static let notice = Font.callout

    /// An opening line, and the details and Tags under the name of an open Recording.
    static let detail = Font.subheadline

    /// The words among them that must not be missed, such as "Not saved".
    static let detailWarning = Font.subheadline.weight(.semibold)

    /// The name of a Tag that can be picked.
    static let chip = Font.subheadline

    /// The date and what else is known of an Entry in a list, section headers and
    /// footers.
    static let small = Font.footnote

    /// How the Transcription of an Entry stands, in a list.
    /// The digits of a percentage keep their place.
    static let state = Font.footnote.weight(.semibold).monospacedDigit()

    /// The time of a Segment, with digits that keep their place.
    static let time = Font.footnote.monospacedDigit()

    /// The same for the Segment being played, which so differs by more than its colour.
    static let heardTime = Font.footnote.weight(.semibold).monospacedDigit()

    /// The name in the bar of what is playing.
    static let playingName = Font.subheadline.weight(.semibold)

    /// How fast a Recording is played.
    static let speed = Font.subheadline.weight(.semibold).monospacedDigit()

    /// The symbols of the player.
    static let playerSymbol = Font.title3

    /// Where a search stands among the Matches, with digits that keep their place.
    static let count = Font.callout.monospacedDigit()
  }

  // MARK: Corners

  /// How far corners are rounded. Buttons, chips and text fields are capsules, and
  /// sheets and grouped lists have the system's own corners.
  enum Corner {
    /// The band of the running Entry.
    static let band: CGFloat = 18

    /// The box of a notice.
    static let notice: CGFloat = 18

    /// What is behind a Match, or behind the words being played.
    static let mark: CGFloat = 4

    /// The bar that shows what is playing on another screen.
    static let playing: CGFloat = 18
  }

  // MARK: Distances

  /// How much of a page its notices may take before they scroll by themselves.
  static let noticesShare: CGFloat = 0.4

  /// Distances and sizes, in points. A height is the least there is, since text
  /// grows: give it to `frame(minHeight:)`.
  enum Distance {
    /// From the edge of the phone to what is on a page.
    static let pageMargin: CGFloat = 20

    /// From the edge to what stands at the bottom or in a sheet, and on every side
    /// of a screen that is laid out as one block.
    static let inset: CGFloat = 16

    /// Between the parts of a screen.
    static let parts: CGFloat = 16

    /// Between two buttons that stand apart, side by side.
    static let buttons: CGFloat = 24

    /// Between controls that belong together at the bottom of a screen.
    static let controls: CGFloat = 10

    /// How high what floats at the bottom of a page is, such as the field of a search.
    /// That of the system's bar, whose place it takes.
    static let bottomControl: CGFloat = 48

    /// Between a text and the controls or marks beside it, and between lines of
    /// notices.
    static let besideText: CGFloat = 12

    /// Between things that belong closely together.
    static let close: CGFloat = 8

    /// Between a small symbol or a dot and the text beside it, in a row.
    static let besideIcon: CGFloat = 4

    /// How wide the symbol at the start of a row is, for the names below each other to
    /// begin at one line. It grows with the text.
    static let iconColumn: CGFloat = 28

    /// Above and below what is in a row.
    static let rowPadding: CGFloat = 12

    /// Between the lines of a row.
    static let rowLines: CGFloat = 4

    /// From the edge of the phone to the band of the running Entry.
    static let bandInset: CGFloat = 8

    /// How high the line along the foot of that band is.
    static let bandFoot: CGFloat = 4

    /// How high the bar of a running Transcription is on its page.
    static let progressBar: CGFloat = 6

    /// Between the edge of a notice and what it says.
    static let noticeInset: CGFloat = 14

    /// How high the chip of a Tag is.
    static let chipHeight: CGFloat = 34

    /// Above the page that says that there is nothing to list.
    static let aboveEmptyPage: CGFloat = 60

    /// From the ends of a chip or a text field to its text.
    static let chipInset: CGFloat = 14

    /// Between two chips.
    static let chipGap: CGFloat = 8

    /// Between the name of a Tag and the mark that it is picked.
    static let chipMark: CGFloat = 4

    /// Above and below the text of a chip or a text field, once that has outgrown its
    /// height.
    static let chipPadding: CGFloat = 6

    /// The least size of anything that can be tapped.
    static let touchTarget: CGFloat = 44

    /// Between the lines of a Transcript, besides what its face leaves by itself. It
    /// grows with the text.
    static let transcriptLines: CGFloat = 7

    /// The same for the line in which a search found the words.
    static let foundLines: CGFloat = 4

    /// Between two Segments of a Transcript.
    static let segments: CGFloat = 14

    /// Between the time of a Segment and its text.
    static let besideTime: CGFloat = 18

    /// How far the wash of the Segment being played goes beyond its words.
    static let washMargin: CGFloat = 4

    /// How much of the end of a text may be out of view for the page still to be at the end:
    /// about a line.
    static let nearEnd: CGFloat = 20

    /// How far the first line of the name goes that a page begins with.
    static let nameLine: CGFloat = 44

    /// From the start of the small bar of what is playing to the name in it.
    static let playingInset: CGFloat = 14

    /// From the last button of that bar, which has room of its own, to the end.
    static let playingEnd: CGFloat = 4

    /// How wide the bar beside that Segment is, which tells it apart without colour.
    static let heardBar: CGFloat = 3
  }

  // MARK: The system's bars

  /// Write the titles of the system's bars in ink. The rest of a bar stays as it is.
  /// SwiftUI has no way to say so, and UIKit takes it only before the first bar is
  /// made.
  @MainActor static func inkBarTitles() {
    let ink: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor(Palette.ink)]
    UINavigationBar.appearance().titleTextAttributes = ink
    UINavigationBar.appearance().largeTitleTextAttributes = ink
  }
}

extension UIColor {
  /// Make the colour that is the light or the dark form of `shade`, as the phone is
  /// set, and in either the clearer one with Increase Contrast.
  ///
  /// Every colour of the theme but the tint comes through here. The tint has the same
  /// four forms in `Assets.xcassets`.
  fileprivate convenience init(_ shade: Palette.Shade) {
    self.init(dynamicProvider: { traits in
      let isDark = traits.userInterfaceStyle == .dark
      let isHigh = traits.accessibilityContrast == .high
      let hex =
        isHigh
        ? (isDark ? shade.highDark : shade.highLight) : (isDark ? shade.dark : shade.light)
      return UIColor(
        red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    })
  }
}

extension Color {
  fileprivate init(_ shade: Palette.Shade) {
    self.init(uiColor: UIColor(shade))
  }
}

/// The main button of a screen: the system's, filled with blue.
///
/// The system would fill it with the tint and always write in white, which cannot
/// be read on the blue of the dark.
struct ProminentButtonStyle: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    ProminentButton(configuration: configuration)
  }
}

/// A view of its own, because only a view is told whether it is enabled.
private struct ProminentButton: View {
  let configuration: PrimitiveButtonStyleConfiguration

  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    Button(role: configuration.role) {
      configuration.trigger()
    } label: {
      configuration.label
        .foregroundStyle(isEnabled ? Theme.onBlue : Theme.faint)
    }
    .buttonStyle(.borderedProminent)
    .tint(Theme.blueFill)
  }
}

extension DynamicTypeSize {
  /// Lay things out side by side, or below each other at the largest text sizes, where there
  /// is no room beside anything. `alignment` and `spacing` are those of the line.
  func sideBySide(
    alignment: VerticalAlignment = .center, spacing: CGFloat? = nil
  ) -> AnyLayout {
    isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Distance.rowLines))
      : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
  }
}

extension View {
  /// Write what the system writes in this view in the theme's inks, for its own views
  /// that take no colour, such as `ContentUnavailableView`. Not for a view with
  /// buttons, which would lose their blue.
  func inks() -> some View {
    foregroundStyle(Theme.ink, Theme.ink2, Theme.ink3)
  }

  /// Give a grouped list the background of a sheet. Its sections take
  /// `sheetCells()`.
  func sheetBackground() -> some View {
    scrollContentBackground(.hidden)
      .background(Theme.raised)
  }

  /// Give the rows of a section or a list on `sheetBackground()` their colours.
  func sheetCells() -> some View {
    listRowBackground(Theme.cell)
      .listRowSeparatorTint(Theme.cellLine)
  }
}

/// Show the name of a Folder beside its symbol, which is blue since a tap opens it.
struct FolderLabel: View {
  let name: String

  var body: some View {
    Label {
      Text(name)
        .font(Theme.Style.folderName)
        .foregroundStyle(Theme.ink)
    } icon: {
      Image(systemName: "folder")
        .foregroundStyle(Theme.blue)
    }
    .labelStyle(RowLabelStyle())
  }
}

/// Show the symbol of a row beside its text, and above it in the largest text.
///
/// The system's own way of doing it in a list keeps the symbol in a column at the start of
/// the first line alone, and in the largest text the lines after it run under the symbol,
/// with words broken for want of width.
struct RowLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    RowLabel(configuration: configuration)
  }
}

/// A view of its own, because only a view is told how large the text is.
private struct RowLabel: View {
  let configuration: LabelStyleConfiguration

  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .body) private var iconColumn = Theme.Distance.iconColumn

  var body: some View {
    let isStacked = typeSize.isAccessibilitySize
    let layout = typeSize.sideBySide(spacing: Theme.Distance.besideText)
    layout {
      configuration.icon
        .imageScale(.large)
        .frame(minWidth: isStacked ? 0 : iconColumn)
      configuration.title
    }
  }
}

/// Keep a small symbol close to its text, which a list would set far apart.
struct CloseLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.besideIcon) {
      configuration.icon
      configuration.title
    }
  }
}

/// Show what a button in the bar at the bottom does in words, with its symbol before them.
///
/// The bar leaves out the words of a `Label`, whatever its style, and shows both parts only
/// of what is not one. Like the system's own, it stops growing with the text and shows
/// itself large when held instead.
struct BarButtonLabel: View {
  let title: String
  let symbol: String

  /// What is written of the `title` where there is no room for all of it, or `nil` for the
  /// whole. VoiceOver says all of it all the same.
  var shortTitle: String?

  /// What it is written in, or `nil` for the colour of its button. It has to be said here,
  /// because the bar gives a destructive button a red of its own.
  var color: Color?

  var body: some View {
    if let color {
      words.foregroundStyle(color)
    } else {
      words
    }
  }

  private var words: some View {
    HStack(spacing: Theme.Distance.besideIcon) {
      Image(systemName: symbol)
        .accessibilityHidden(true)
      Text(shortTitle ?? title)
        .accessibilityLabel(title)
    }
    .font(Theme.Style.barButton)
    .fixedSize()
    .dynamicTypeSize(...DynamicTypeSize.large)
    .accessibilityShowsLargeContentViewer {
      Label(title, systemImage: symbol)
    }
  }
}

/// Make a change that the system then shows by moving things, such as the rows of a list, or
/// at once with Reduce Motion.
@MainActor func withSystemAnimation<Result>(_ change: () throws -> Result) rethrows -> Result {
  try withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .default, change)
}
