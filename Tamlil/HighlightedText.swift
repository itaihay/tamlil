import SwiftUI

extension AttributedString {
  /// Write out `text` from `start`, or from its beginning, with each of the
  /// `ranges` highlighted and the one at index `current` standing out.
  ///
  /// The ranges are those of a search: in order, apart from each other, and all
  /// after `start`.
  init(
    _ text: String, from start: String.Index? = nil, highlighting ranges: [Range<String.Index>],
    current: Int? = nil
  ) {
    self.init()
    var written = start ?? text.startIndex
    for (index, range) in ranges.enumerated() {
      append(AttributedString(text[written..<range.lowerBound]))
      var match = AttributedString(text[range])
      if index == current {
        match.backgroundColor = Theme.currentMatch
        match.foregroundColor = Theme.onCurrentMatch
      } else {
        match.backgroundColor = Theme.match
      }
      append(match)
      written = range.upperBound
    }
    append(AttributedString(text[written...]))
  }

  /// Write out the `time` at the start of a line of a Transcript, quieter than what
  /// was said.
  init(time: String) {
    self.init(time)
    self.foregroundColor = Theme.ink3
  }
}
