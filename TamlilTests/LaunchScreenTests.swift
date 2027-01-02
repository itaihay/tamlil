import TamlilCore
import Testing
import UIKit

@testable import Tamlil

/// Specify the screen iOS shows while the app starts. `Info.plist` names what is on it, and
/// iOS says nothing about a name that it can't find.
@Suite struct LaunchScreenTests {
  private func named(_ key: String) throws -> String {
    let screen = Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any]
    return try #require(screen?[key] as? String)
  }

  @Test func showsAPictureTheAppHas() throws {
    #expect(UIImage(named: try named("UIImageName")) != nil)
  }

  /// Guard the color of the first page, which the asset catalog repeats, against a change in
  /// the palette alone: the page would then come up with a flash.
  @Test func hasTheColorOfThePage() throws {
    let background = try #require(UIColor(named: try named("UIColorName")))

    #expect(hex(of: background, .light) == Palette.paper.light)
    #expect(hex(of: background, .dark) == Palette.paper.dark)
  }

  /// Return `color` as 0xRRGGBB, as the phone shows it when it is set so.
  private func hex(of color: UIColor, _ style: UIUserInterfaceStyle) -> UInt32 {
    let traits = UITraitCollection(userInterfaceStyle: style)
    var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    return [red, green, blue].reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
  }
}
