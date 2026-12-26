import SwiftUI
import UIKit

extension AttributedString {
  /// Write out `text` from `start`, or from its beginning, with each of the
  /// `ranges` highlighted.
  ///
  /// The ranges are those of a search: in order, apart from each other, and all
  /// after `start`.
  init(
    _ text: String, from start: String.Index? = nil, highlighting ranges: [Range<String.Index>]
  ) {
    self.init()
    var written = start ?? text.startIndex
    for range in ranges {
      append(AttributedString(text[written..<range.lowerBound]))
      var match = AttributedString(text[range])
      match.backgroundColor = Color.match
      append(match)
      written = range.upperBound
    }
    append(AttributedString(text[written...]))
  }
}

extension NSMutableAttributedString {
  /// Highlight each of the `ranges` of `text`, which is written here from `offset`
  /// on, with the one at index `current` standing out.
  func highlight(
    _ ranges: [Range<String.Index>], of text: String, from offset: Int, current: Int?
  ) {
    for (index, range) in ranges.enumerated() {
      var place = NSRange(range, in: text)
      place.location += offset
      if index == current {
        addAttributes(
          [.backgroundColor: UIColor(Color.orange), .foregroundColor: UIColor.black],
          range: place)
      } else {
        addAttribute(.backgroundColor, value: UIColor(Color.match), range: place)
      }
    }
  }
}

extension Color {
  /// What is behind the words a search found.
  fileprivate static let match = Color.yellow.opacity(0.4)
}
