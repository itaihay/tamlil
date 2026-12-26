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

/// Show one Segment of a Transcript as a line whose text can be selected, and from
/// which playing can start.
struct TranscriptLine: View {
  let segment: Segment
  let index: Int
  let includesTimestamp: Bool

  /// What a search found in it.
  let highlights: TranscriptSearch.Highlights

  let heard: HeardLine

  /// Called when the person asks to play from this line.
  let play: () -> Void

  /// Called when the person selects some of its text.
  let select: () -> Void

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.legibilityWeight) private var weight

  var body: some View {
    LineText(
      content: LineText.Content(
        segment: segment, includesTimestamp: includesTimestamp, highlights: highlights,
        typeSize: typeSize, weight: weight),
      play: play, select: select
    )
    .frame(maxWidth: .infinity, alignment: .leading)
    // Room for the bar of the line being heard. Every line has it, so that no text
    // moves when the next one is heard.
    .padding(.horizontal, 8)
    .background { HeardMark(heard: heard, index: index) }
  }
}

/// Mark the line at `index` while it is the one being heard: a tint behind the
/// whole line, where a search only colours words, and a bar beside it, which tells
/// it apart without colour.
///
/// It is a view of its own so that nothing else of a line is looked at again when
/// another one is heard.
private struct HeardMark: View {
  let heard: HeardLine
  let index: Int

  var body: some View {
    if heard.index == index {
      ZStack(alignment: .leading) {
        Color.accentColor.opacity(0.15)
        Color.accentColor.frame(width: 3)
      }
      .accessibilityHidden(true)
    }
  }
}

/// Show the text of one line with views of UIKit, because the menu of a selection in
/// a SwiftUI `Text` cannot be added to.
///
/// SwiftUI looks at it again far more often than it changes, so the text is written
/// and measured only when it is different.
private struct LineText: UIViewRepresentable {
  /// Everything that decides how the line looks.
  struct Content: Equatable {
    let segment: Segment
    let includesTimestamp: Bool
    let highlights: TranscriptSearch.Highlights
    let typeSize: DynamicTypeSize
    let weight: LegibilityWeight?
  }

  let content: Content
  let play: () -> Void
  let select: () -> Void

  func makeCoordinator() -> LineTextCoordinator { LineTextCoordinator(play: play, select: select) }

  func makeUIView(context: Context) -> LineTextView {
    LineTextView(delegate: context.coordinator)
  }

  func updateUIView(_ view: LineTextView, context: Context) {
    let coordinator = context.coordinator
    coordinator.play = play
    coordinator.select = select
    guard coordinator.content != content else { return }
    coordinator.content = content
    coordinator.measured = nil
    let text = LineTextCoordinator.text(of: content)
    let prefix = content.segment.prefix(includingTimestamp: content.includesTimestamp)
    view.show(text, timestamp: NSRange(location: 0, length: prefix.utf16.count))
    view.invalidateIntrinsicContentSize()
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize, uiView view: LineTextView, context: Context
  ) -> CGSize? {
    guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
    if let measured = context.coordinator.measured, measured.width == width { return measured }
    let size = CGSize(width: width, height: view.height(for: width))
    context.coordinator.measured = size
    return size
  }
}

/// Write the text of one line, and answer its view when the person selects
/// some of it, holds it or taps its timestamp.
@MainActor
private final class LineTextCoordinator: NSObject, UITextViewDelegate {
  static let playTitle = "Play from Here"

  /// The text is Hebrew, so a line starts at the right edge even if its first word
  /// is English.
  private static let rightToLeft: NSParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.baseWritingDirection = .rightToLeft
    // Not the natural one, which in a label is that of the interface's language.
    style.alignment = .right
    return style
  }()

  var play: () -> Void
  var select: () -> Void

  /// What the text view shows by now, and the size it was last found to have.
  var content: LineText.Content?
  var measured: CGSize?

  init(play: @escaping () -> Void, select: @escaping () -> Void) {
    self.play = play
    self.select = select
  }

  /// Write out the line, with its timestamp in the colour of a button and any Matches in it
  /// highlighted, in the font and size of all other text.
  static func text(of content: LineText.Content) -> NSAttributedString {
    let segment = content.segment
    let prefix = segment.prefix(includingTimestamp: content.includesTimestamp)
    let traits = UITraitCollection {
      $0.preferredContentSizeCategory = UIContentSizeCategory(content.typeSize)
      $0.legibilityWeight = UILegibilityWeight(content.weight)
    }
    let text = NSMutableAttributedString(
      string: prefix + segment.text,
      attributes: [
        .font: UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits),
        .foregroundColor: UIColor.label,
        .paragraphStyle: rightToLeft,
      ])
    // The colour alone tells that it can be tapped, since a line under each one would
    // draw the eye away from the text.
    text.addAttribute(
      .foregroundColor, value: UIColor.tintColor,
      range: NSRange(location: 0, length: prefix.utf16.count))
    text.highlight(
      content.highlights.ranges, of: segment.text, from: prefix.utf16.count,
      current: content.highlights.current)
    return text
  }

  func textViewDidChangeSelection(_ textView: UITextView) {
    if textView.selectedRange.length > 0 { select() }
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
      self?.play()
    }
  }
}

/// Show the text of one line in a label, until the person touches it: then a text
/// view takes the place of the label, and that touch can already select some of the
/// text. The timestamp is tapped here, whichever of the two is shown.
///
/// A text view for every line would make a Transcript of hours scroll in jerks. A
/// label costs no more than a `Text`.
final class LineTextView: UIView {
  /// Whether VoiceOver or Switch Control is at a line, which it would lose if that
  /// line were scrolled away.
  static var isInFocus: Bool {
    guard UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
    else { return false }
    return UIAccessibility.focusedElement(using: nil) is LineTextView
  }

  private let label = UILabel()

  /// How large the timestamp is that the line starts with, at its right edge.
  private var timestampSize = CGSize.zero

  /// What takes the place of the label once the line was touched.
  private var selectable: SelectableLineText?

  private weak var delegate: LineTextCoordinator?

  fileprivate init(delegate: LineTextCoordinator) {
    self.delegate = delegate
    super.init(frame: .zero)
    label.numberOfLines = 0
    addSubview(label)
    let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
    // The text view goes by taps of its own, such as the one that ends a selection.
    tap.delegate = self
    addGestureRecognizer(tap)
    // One element, whichever of the two is shown, that VoiceOver reads as text and
    // offers to play from.
    isAccessibilityElement = true
    accessibilityTraits = .staticText
    accessibilityCustomActions = [
      UIAccessibilityCustomAction(name: LineTextCoordinator.playTitle) { [weak delegate] _ in
        delegate?.play()
        return true
      }
    ]
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Lines are not made from a storyboard.") }

  /// Show `text`, which starts with its `timestamp`, unless that is empty.
  func show(_ text: NSAttributedString, timestamp: NSRange) {
    label.attributedText = text
    selectable?.attributedText = text
    accessibilityLabel = text.string
    timestampSize = timestamp.length > 0 ? text.attributedSubstring(from: timestamp).size() : .zero
  }

  func height(for width: CGFloat) -> CGFloat {
    label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    label.frame = bounds
    selectable?.frame = bounds
  }

  /// Bring in the text view before it is decided which view the touch goes to.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    if selectable == nil, event?.type != .hover, self.point(inside: point, with: event) {
      becomeSelectable()
    }
    return super.hitTest(point, with: event)
  }

  @objc private func tapped(_ tap: UITapGestureRecognizer) {
    let point = tap.location(in: self)
    guard point.x >= bounds.width - timestampSize.width, point.y <= timestampSize.height
    else { return }
    delegate?.play()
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

extension LineTextView: UIGestureRecognizerDelegate {
  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
  ) -> Bool {
    // Not with the scrolling, which a finger on a timestamp may begin.
    !(other is UIPanGestureRecognizer)
  }
}

/// Let the person select some of the text of one line. What is copied from it is plain
/// text, as from the Copy button, and not its colours.
private final class SelectableLineText: UITextView {
  override func copy(_ sender: Any?) {
    UIPasteboard.general.string = (text as NSString).substring(with: selectedRange)
  }
}
