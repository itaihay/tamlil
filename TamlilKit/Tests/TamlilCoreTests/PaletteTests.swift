import Foundation
import TamlilCore
import Testing

/// Specify that what Tamlil writes can be read on what it is written on, in the
/// light and in the dark.
@Suite struct PaletteTests {
  /// Text of one shade on a background of another, as some screen shows it.
  struct Pair: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let text: Palette.Shade
    let background: Palette.Shade

    init(_ testDescription: String, _ text: Palette.Shade, _ background: Palette.Shade) {
      self.testDescription = testDescription
      self.text = text
      self.background = background
    }
  }

  /// Every pair a screen may use. One that is missing here was not checked.
  static let pairs: [Pair] = [
    Pair("ink on paper", Palette.ink, Palette.paper),
    Pair("ink on raised", Palette.ink, Palette.raised),
    Pair("ink on a cell", Palette.ink, Palette.cell),
    Pair("ink on fill", Palette.ink, Palette.fill),
    Pair("ink on the blue wash", Palette.ink, Palette.blueWash),
    Pair("ink on the violet wash", Palette.ink, Palette.violetWash),
    Pair("ink on a Match", Palette.ink, Palette.match),
    Pair("ink 2 on paper", Palette.ink2, Palette.paper),
    Pair("ink 2 on raised", Palette.ink2, Palette.raised),
    Pair("ink 2 on a cell", Palette.ink2, Palette.cell),
    Pair("ink 2 on fill", Palette.ink2, Palette.fill),
    Pair("ink 3 on paper", Palette.ink3, Palette.paper),
    Pair("ink 3 on raised", Palette.ink3, Palette.raised),
    Pair("the line being spoken on paper", Palette.unfinished, Palette.paper),
    Pair("ink for washes on the blue wash", Palette.inkOnWash, Palette.blueWash),
    Pair("ink for washes on the violet wash", Palette.inkOnWash, Palette.violetWash),
    Pair("blue on paper", Palette.blue, Palette.paper),
    Pair("blue on raised", Palette.blue, Palette.raised),
    Pair("blue on a cell", Palette.blue, Palette.cell),
    Pair("blue on fill", Palette.blue, Palette.fill),
    Pair("blue on the blue wash", Palette.blue, Palette.blueWash),
    Pair("on a blue button", Palette.onBlue, Palette.blueFill),
    Pair("violet on paper", Palette.violet, Palette.paper),
    Pair("violet on raised", Palette.violet, Palette.raised),
    // What the glass of the bar at the top looks like with the page scrolled below it.
    Pair("violet in the bar", Palette.violet, Palette.Shade(light: 0xf5f8fd, dark: 0x25263a)),
    Pair("violet on the violet wash", Palette.violet, Palette.violetWash),
    Pair("violet on the blue wash", Palette.violet, Palette.blueWash),
    Pair("on the current Match", Palette.onViolet, Palette.violetFill),
    Pair("warning on paper", Palette.warning, Palette.paper),
    Pair("warning on raised", Palette.warning, Palette.raised),
    Pair("warning on a cell", Palette.warning, Palette.cell),
    Pair("warning on fill", Palette.warning, Palette.fill),
    Pair("warning on the blue wash", Palette.warning, Palette.blueWash),
    Pair("danger on paper", Palette.danger, Palette.paper),
    Pair("danger on raised", Palette.danger, Palette.raised),
    Pair("danger on a cell", Palette.danger, Palette.cell),
    // The system writes in white on what a swipe uncovers.
    Pair("white on Delete", Palette.Shade(light: 0xffffff, dark: 0xffffff), Palette.dangerFill),
  ]

  /// Guard the 4.5 to 1 that text needs, which several of Catppuccin's own light
  /// colours miss.
  @Test(arguments: pairs) func textCanBeRead(_ pair: Pair) {
    #expect(contrast(pair.text.light, pair.background.light) >= 4.5)
    #expect(contrast(pair.text.dark, pair.background.dark) >= 4.5)
  }

  /// Guard the 7 to 1 of Increase Contrast, for the person who asked the phone for it.
  @Test(arguments: pairs) func textCanBeReadMoreEasily(_ pair: Pair) {
    #expect(contrast(pair.text.highLight, pair.background.highLight) >= 7)
    #expect(contrast(pair.text.highDark, pair.background.highDark) >= 7)
  }

  /// Guard marks and lines, which are quiet otherwise, against staying faint for that person.
  @Test func marksAndLinesAreClearWithIncreaseContrast() {
    for (mark, background) in [
      (Palette.faint, Palette.paper), (Palette.faint, Palette.cell),
      (Palette.faint, Palette.blueWash), (Palette.line, Palette.paper),
      (Palette.cellLine, Palette.cell), (Palette.violetFill, Palette.violetWash),
      (Palette.violetFill, Palette.match), (Palette.blue, Palette.blueWash),
    ] {
      #expect(contrast(mark.highLight, background.highLight) >= 3)
      #expect(contrast(mark.highDark, background.highDark) >= 3)
    }
  }

  /// Guard the line that is still being spoken against looking finished. In the light this is
  /// all that a colour can do, so the line also ends in an ellipsis.
  @Test func theLineBeingSpokenIsDimmed() {
    #expect(contrast(Palette.ink.light, Palette.unfinished.light) >= 1.5)
    #expect(contrast(Palette.ink.dark, Palette.unfinished.dark) >= 1.5)
  }

  /// Guard the current Match against looking like the others to a person who
  /// cannot tell their colours apart.
  @Test func theCurrentMatchStandsOut() {
    #expect(contrast(Palette.violetFill.light, Palette.match.light) >= 3)
    #expect(contrast(Palette.violetFill.dark, Palette.match.dark) >= 3)
  }

  /// Guard the measure itself, with values published for WCAG 2.
  @Test func measuresContrastAsWCAGDoes() {
    #expect(contrast(0x000000, 0xffffff) == 21)
    #expect(abs(contrast(0x767676, 0xffffff) - 4.54) < 0.01)
  }

  /// Return how far apart two colours are in lightness, by the formula of WCAG 2.
  private func contrast(_ one: UInt32, _ other: UInt32) -> Double {
    let lighter = max(luminance(one), luminance(other))
    let darker = min(luminance(one), luminance(other))
    return (lighter + 0.05) / (darker + 0.05)
  }

  private func luminance(_ hex: UInt32) -> Double {
    func linear(_ shift: UInt32) -> Double {
      let value = Double((hex >> shift) & 0xff) / 255
      return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
  }
}
