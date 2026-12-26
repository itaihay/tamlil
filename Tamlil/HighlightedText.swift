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
      match.backgroundColor = Theme.match
      append(match)
      written = range.upperBound
    }
    append(AttributedString(text[written...]))
  }
}

extension NSMutableAttributedString {
  /// Highlight each of the `ranges` of `text`, which is all that is written here, with
  /// the one at index `current` standing out.
  func highlight(_ ranges: [Range<String.Index>], of text: String, current: Int?) {
    for (index, range) in ranges.enumerated() {
      let place = NSRange(range, in: text)
      if index == current {
        addAttributes(
          [
            .backgroundColor: Theme.Drawn.currentMatch,
            .foregroundColor: Theme.Drawn.onCurrentMatch,
          ], range: place)
      } else {
        addAttribute(.backgroundColor, value: Theme.Drawn.match, range: place)
      }
    }
  }
}
