import SwiftUI
import TamlilCore
import UIKit

/// Hold which line of an open Transcript is being heard, if any.
///
/// It is an object so that only the lines look at it, and the screen around them
/// is left alone when it changes.
@MainActor
@Observable
final class HeardLine {
  var index: Int?
}

/// Show one line of a finished Transcript, marked while it is the one being heard,
/// with text that can be selected and from which playing can start.
///
/// It is a view of its own so that nothing but the lines is looked at again when another
/// one is heard.
struct TranscriptLine: View {
  let line: SpokenLine
  let index: Int
  let includesTimestamp: Bool

  /// The time of the last line there is.
  let latestTime: String?

  /// What a search found in it.
  let highlights: TranscriptSearch.Highlights

  let heard: HeardLine

  /// Called when the person asks to play from this line.
  let play: () -> Void

  /// Called when the person selects some of its text.
  let select: () -> Void

  var body: some View {
    let isHeard = heard.index == index

    SegmentParagraph(
      text: line.text, speaker: line.speakerText, highlights: highlights,
      time: includesTimestamp ? line.startText : nil, latestTime: latestTime,
      isHeard: isHeard, touch: SegmentParagraph.Touch(play: play, select: select)
    )
    .overlay(alignment: .leading) {
      if isHeard {
        // Which tells it apart without colour. In the margin, so that no text moves for it.
        Capsule()
          .fill(Theme.blue)
          .frame(width: Theme.Distance.heardBar)
          .frame(width: Theme.Distance.pageMargin)
          .padding(.leading, -Theme.Distance.pageMargin)
          .accessibilityHidden(true)
      }
    }
    // The bar is at the side where the text starts.
    .environment(\.layoutDirection, .rightToLeft)
  }
}

/// Set one Segment as a paragraph of a Transcript, with its time beside it and out of
/// the sentence.
struct SegmentParagraph: View {
  /// What a finger on a paragraph can do, once its Transcript is finished.
  struct Touch {
    /// Play from its start.
    let play: () -> Void

    /// Called when some of its text is selected.
    let select: () -> Void
  }

  /// What was said.
  let text: String

  /// What names its Speaker before that, if anything.
  var speaker: String?

  /// What a search found in it.
  var highlights = TranscriptSearch.Highlights()

  /// When it was said, or `nil` for the text to take the whole width.
  let time: String?

  /// The time of the last Segment there is. No other is longer, so every paragraph leaves
  /// room for it, and all texts start at one line.
  let latestTime: String?

  /// Whether it is what is being heard.
  var isHeard = false

  /// What it can do, or `nil` while its text can neither be selected nor played.
  var touch: Touch?

  @Environment(TextSizeSetting.self) private var textSize: TextSizeSetting?
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.legibilityWeight) private var weight

  /// The space between lines at the phone's text size.
  @ScaledMetric(relativeTo: .body) private var lineSpacing = Theme.Distance.transcriptLines

  var body: some View {
    let size = textSize?.size ?? .standard
    let font = Theme.Style.transcript(size, at: typeSize, isBold: weight == .bold)
    let speakerFont = Theme.Style.transcript(size, at: typeSize, isBold: true)

    // In the largest text the time goes above, where it does not take half of the width.
    let layout = typeSize.sideBySide(
      alignment: .firstTextBaseline, spacing: Theme.Distance.besideTime)
    layout {
      if let time {
        timeMark(time)
          // The text reads it out, as one stop for VoiceOver, and offers to play.
          .accessibilityHidden(true)
      }
      LineText(
        content: LineText.Content(
          text: text, speaker: speaker, time: time, highlights: highlights,
          font: font, speakerFont: speakerFont,
          lineSpacing: lineSpacing * size.scale),
        isHeard: isHeard, touch: touch
      )
      // Said here, because SwiftUI does not know where a view of UIKit has its text.
      .alignmentGuide(.firstTextBaseline) { _ in font.ascender }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // The text is Hebrew, so it starts at the right edge whatever the language of the
    // interface around it.
    .environment(\.layoutDirection, .rightToLeft)
  }

  /// Show the time, in blue once a tap plays from it, as all that can be tapped is. That of
  /// the line being heard is bold too.
  @ViewBuilder private func timeMark(_ time: String) -> some View {
    let mark = ZStack(alignment: .leading) {
      // As wide as the widest, so that no text moves when another line is heard.
      Text(latestTime ?? time)
        .font(Theme.Style.heardTime)
        .hidden()
      Text(time)
        .font(isHeard ? Theme.Style.heardTime : Theme.Style.time)
        .foregroundStyle(touch == nil ? Theme.ink3 : Theme.blue)
    }
    .fixedSize()

    if let touch {
      Button(action: touch.play) {
        // Digits are small for a finger.
        mark.contentShape(Rectangle().inset(by: -Theme.Distance.close))
      }
      .buttonStyle(.plain)
    } else {
      mark
    }
  }
}

/// Show the text of one paragraph with views of UIKit, because the menu of a selection
/// in a SwiftUI `Text` cannot be added to.
///
/// SwiftUI looks at it again far more often than it changes, so the text is written
/// and measured only when it is different.
private struct LineText: UIViewRepresentable {
  /// Everything that decides how the text looks and how much room it takes.
  struct Content: Equatable {
    let text: String

    /// What names its Speaker. It stands before the text as a part of the paragraph, for the
    /// line to read, wrap and be selected as it is copied.
    let speaker: String?

    /// The time shown beside it, for VoiceOver to read first.
    let time: String?

    let highlights: TranscriptSearch.Highlights
    let font: UIFont

    /// The font of the Speaker, which is the bold one of the same size.
    let speakerFont: UIFont

    /// The space between its lines.
    let lineSpacing: CGFloat
  }

  let content: Content
  let isHeard: Bool
  let touch: SegmentParagraph.Touch?

  func makeCoordinator() -> LineTextCoordinator { LineTextCoordinator() }

  func makeUIView(context: Context) -> LineTextView {
    LineTextView(delegate: context.coordinator)
  }

  func updateUIView(_ view: LineTextView, context: Context) {
    let coordinator = context.coordinator
    coordinator.touch = touch
    view.canBeTouched = touch != nil
    view.isHeard = isHeard
    guard coordinator.content != content else { return }
    coordinator.content = content
    coordinator.measured = nil
    view.show(
      LineTextCoordinator.text(of: content), font: content.font, lineSpacing: content.lineSpacing)
    let text = [content.speaker, content.text].compactMap(\.self).joined(separator: " ")
    view.accessibilityLabel = content.time.map { "\($0), \(text)" } ?? text
    view.invalidateIntrinsicContentSize()
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize, uiView view: LineTextView, context: Context
  ) -> CGSize? {
    guard let width = proposal.width, width.isFinite else {
      return view.size(for: .greatestFiniteMagnitude)
    }
    // Asked by a layout that wants to know how narrow it can be.
    guard width > 0 else { return .zero }
    if let measured = context.coordinator.measured, measured.width == width { return measured }
    let size = CGSize(width: width, height: view.size(for: width).height)
    context.coordinator.measured = size
    return size
  }
}

/// Write the text of one paragraph, and answer its view when the person selects some of
/// it or holds it.
@MainActor
private final class LineTextCoordinator: NSObject, UITextViewDelegate {
  static let playTitle = "Play from Here"

  var touch: SegmentParagraph.Touch?

  /// What the view shows by now, and the size it was last found to have.
  var content: LineText.Content?
  var measured: CGSize?

  /// Write out the text with any Matches in it highlighted.
  static func text(of content: LineText.Content) -> NSAttributedString {
    let style = NSMutableParagraphStyle()
    // The text is Hebrew, so a line starts at the right edge even if its first word
    // is English.
    style.baseWritingDirection = .rightToLeft
    // Not the natural one, which in a label is that of the interface's language.
    style.alignment = .right
    style.lineSpacing = content.lineSpacing
    let text = NSMutableAttributedString(
      string: content.text,
      attributes: [
        .font: content.font,
        .foregroundColor: Theme.Drawn.ink,
        .paragraphStyle: style,
      ])
    text.highlight(
      content.highlights.ranges, of: content.text, current: content.highlights.current)
    if let speaker = content.speaker {
      // Only now, since the places of the Matches are counted without it.
      text.insert(
        NSAttributedString(
          string: "\(speaker) ",
          attributes: [
            .font: content.speakerFont, .foregroundColor: Theme.Drawn.ink, .paragraphStyle: style,
          ]), at: 0)
    }
    return text
  }

  func textViewDidChangeSelection(_ textView: UITextView) {
    if textView.selectedRange.length > 0 { touch?.select() }
  }

  /// Offer to play first and leave the rest of the menu, such as Copy, as it is.
  func textView(
    _ textView: UITextView, editMenuForTextIn range: NSRange,
    suggestedActions: [UIMenuElement]
  ) -> UIMenu? {
    UIMenu(children: [playAction(in: textView)] + suggestedActions)
  }

  private func playAction(in textView: UITextView) -> UIAction {
    UIAction(title: Self.playTitle, image: UIImage(systemName: "play")) {
      [weak self, weak textView] _ in
      // The words were selected only to get at the menu.
      textView?.selectedTextRange = nil
      self?.touch?.play()
    }
  }
}

/// Show the text of one paragraph in a label, until the person touches it: then a text
/// view takes the place of the label, and that touch can already select some of the
/// text. Behind either is the wash of the line being heard.
///
/// A text view for every line would make a Transcript of hours scroll in jerks. A
/// label costs no more than a `Text`.
final class LineTextView: UIView {
  /// Whether VoiceOver or Switch Control is on, which would lose its place if what it is
  /// at were scrolled away.
  static var isReadByAssistant: Bool {
    UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
  }

  /// Whether either of them is at a line.
  static var isInFocus: Bool {
    isReadByAssistant && UIAccessibility.focusedElement(using: nil) is LineTextView
  }

  /// Whether some of the text can be selected and playing can start from it.
  var canBeTouched = false {
    didSet {
      guard canBeTouched != oldValue else { return }
      accessibilityCustomActions = canBeTouched ? [playAction] : nil
    }
  }

  /// Whether to show it as the line being heard.
  var isHeard = false {
    didSet {
      guard isHeard != oldValue else { return }
      wash.isHidden = !isHeard
      accessibilityValue = isHeard ? "Being heard" : nil
      setNeedsLayout()
    }
  }

  private let wash = LineWash()
  private let label = UILabel()

  /// What takes the place of the label once the line was touched.
  private var selectable: SelectableLineText?

  private weak var delegate: LineTextCoordinator?

  private var playAction: UIAccessibilityCustomAction {
    UIAccessibilityCustomAction(name: LineTextCoordinator.playTitle) { [weak delegate] _ in
      delegate?.touch?.play()
      return true
    }
  }

  fileprivate init(delegate: LineTextCoordinator) {
    self.delegate = delegate
    super.init(frame: .zero)
    wash.isHidden = true
    addSubview(wash)
    label.numberOfLines = 0
    addSubview(label)
    // One element, whichever of the two is shown, that VoiceOver reads as text and
    // offers to play from.
    isAccessibilityElement = true
    accessibilityTraits = .staticText
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Lines are not made from a storyboard.") }

  /// Show `text`, all of which is in `font`, or bold in the same size, with `lineSpacing` between
  /// its lines.
  func show(_ text: NSAttributedString, font: UIFont, lineSpacing: CGFloat) {
    label.attributedText = text
    selectable?.attributedText = text
    wash.text = text
    wash.font = font
    wash.lineSpacing = lineSpacing
    setNeedsLayout()
  }

  /// Return how much room the text takes if it is no wider than `width`.
  func size(for width: CGFloat) -> CGSize {
    label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    label.frame = bounds
    selectable?.frame = bounds
    if isHeard { wash.lay(behind: bounds) }
  }

  /// Bring in the text view before it is decided which view the touch goes to.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    if canBeTouched, selectable == nil, event?.type != .hover,
      self.point(inside: point, with: event)
    {
      becomeSelectable()
    }
    return super.hitTest(point, with: event)
  }

  private func becomeSelectable() {
    let view = SelectableLineText()
    view.isEditable = false
    // The whole Transcript scrolls, and not each line.
    view.isScrollEnabled = false
    view.backgroundColor = .clear
    // The text must stay exactly where it is in the label, which has no margins and
    // puts no extra space between lines.
    view.textContainerInset = .zero
    view.textContainer.lineFragmentPadding = 0
    view.textLayoutManager?.usesFontLeading = false
    view.delegate = delegate
    view.attributedText = label.attributedText
    view.frame = bounds
    addSubview(view)
    selectable = view
    label.isHidden = true
  }
}

/// Draw the wash of the line being heard: behind the words of each of its lines, and no
/// further than they go.
///
/// Not the background colour of the text, which has neither margin nor corners and is
/// what tells a Match.
private final class LineWash: UIView {
  var text = NSAttributedString()
  var font = UIFont.preferredFont(forTextStyle: .body)
  var lineSpacing: CGFloat = 0

  /// What is behind each line, in this view.
  private var lines: [CGRect] = []

  init() {
    super.init(frame: .zero)
    backgroundColor = .clear
    isUserInteractionEnabled = false
    contentMode = .redraw
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Washes are not made from a storyboard.") }

  /// Go behind the text, which is laid out in `bounds` of the view around it.
  func lay(behind bounds: CGRect) {
    let margin = CGSize(width: Theme.Distance.washMargin, height: lineSpacing / 2)
    frame = bounds.insetBy(dx: -margin.width, dy: -margin.height)
    // The lines are found by the same rules as those of the label, which does not tell.
    let storage = NSTextStorage(attributedString: text)
    let manager = NSLayoutManager()
    manager.usesFontLeading = false
    let container = NSTextContainer(
      size: CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)

    var found: [CGRect] = []
    let height = font.ascender - font.descender + lineSpacing
    withExtendedLifetime(storage) {
      let all = manager.glyphRange(for: container)
      manager.enumerateLineFragments(forGlyphRange: all) { fragment, used, _, glyphs, _ in
        let baseline = fragment.minY + manager.location(forGlyphAt: glyphs.location).y
        // The margin above and beside the first line is where this view begins.
        found.append(
          CGRect(
            x: used.minX, y: baseline - self.font.ascender,
            width: used.width + 2 * margin.width, height: height))
      }
    }
    lines = found
    setNeedsDisplay()
  }

  override func draw(_ rect: CGRect) {
    Theme.Drawn.blueWash.setFill()
    for line in lines {
      UIBezierPath(roundedRect: line, cornerRadius: Theme.Corner.mark).fill()
    }
  }
}

/// Let the person select some of the text of one line. What is copied from it is plain
/// text, as from the Copy button, and not its colours.
private final class SelectableLineText: UITextView {
  override func copy(_ sender: Any?) {
    UIPasteboard.general.string = (text as NSString).substring(with: selectedRange)
  }
}
