import TamlilCore
import Testing
import UIKit

@testable import Tamlil

/// Specify that the tint in the asset catalog is the blue of the palette, which is written
/// down in both.
@Suite struct AccentColorTests {
  /// Guard the controls of the system, which take the tint from the catalog, against another
  /// blue than what is beside them.
  @Test func isTheBlueOfThePalette() throws {
    let accent = try #require(UIColor(named: "AccentColor"))
    let blue = Palette.blue

    #expect(hex(of: accent, .light, .normal) == blue.light)
    #expect(hex(of: accent, .dark, .normal) == blue.dark)
    #expect(hex(of: accent, .light, .high) == blue.highLight)
    #expect(hex(of: accent, .dark, .high) == blue.highDark)
  }

  /// Return `color` as 0xRRGGBB, as the phone shows it when it is set so.
  private func hex(
    of color: UIColor, _ style: UIUserInterfaceStyle, _ contrast: UIAccessibilityContrast
  ) -> UInt32 {
    let traits = UITraitCollection {
      $0.userInterfaceStyle = style
      $0.accessibilityContrast = contrast
    }
    var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    return [red, green, blue].reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
  }
}
