/// The values of Tamlil's colours, in the light and in the dark.
///
/// They are Catppuccin's own (https://github.com/catppuccin/palette), Latte in the
/// light and Mocha in the dark, or its accents mixed with its base for the washes.
/// Where one of them cannot be read as text, which takes a contrast of 4.5 to 1, a
/// darker value stands in for it, and says so.
///
/// They are kept here, apart from the screens, so that `PaletteTests` can check
/// each pair of text and background. What each is for is said in the app's
/// `Theme`, which is where screens take their colours from.
public enum Palette {
  /// One colour in both of its forms, each as 0xRRGGBB.
  public struct Shade: Sendable {
    public let light: UInt32
    public let dark: UInt32

    public init(light: UInt32, dark: UInt32) {
      self.light = light
      self.dark = dark
    }
  }

  // MARK: Backgrounds

  public static let paper = Shade(light: 0xeff1f5, dark: 0x1e1e2e)
  public static let raised = Shade(light: 0xe6e9ef, dark: 0x181825)
  public static let cell = Shade(light: 0xeff1f5, dark: 0x313244)
  public static let fill = Shade(light: 0xdce0e8, dark: 0x313244)

  // MARK: Lines and marks

  public static let line = Shade(light: 0xccd0da, dark: 0x313244)
  /// Mocha's surface 1 in the dark, where `line` is the colour of the cell.
  public static let cellLine = Shade(light: 0xccd0da, dark: 0x45475a)
  public static let faint = Shade(light: 0x9ca0b0, dark: 0x6c7086)

  // MARK: Text

  public static let ink = Shade(light: 0x4c4f69, dark: 0xcdd6f4)
  /// Latte's subtext 1. Its subtext 0, `#6c6f85`, has a contrast of 4.4 on paper.
  public static let ink2 = Shade(light: 0x5c5f77, dark: 0xa6adc8)
  /// The same as `ink2` in the light, where nothing lighter can be read, and Mocha's
  /// overlay 2 in the dark. The overlay 0 of both is `faint`.
  public static let ink3 = Shade(light: 0x5c5f77, dark: 0x9399b2)
  /// A little darker than `ink2` in the light.
  public static let inkOnWash = Shade(light: 0x585b72, dark: 0xa6adc8)

  // MARK: Blue

  /// Latte's blue with 15 % black in the light, since the blue itself has a contrast
  /// of 4.3 on paper.
  ///
  /// The system's own controls take it from `AccentColor` in the app's
  /// `Assets.xcassets`, which has to hold the same values.
  public static let blue = Shade(light: 0x1a57d0, dark: 0x89b4fa)
  public static let blueFill = Shade(light: 0x1e66f5, dark: 0x89b4fa)
  /// White in the light, since Latte's base has a contrast of 4.3 on its blue.
  public static let onBlue = Shade(light: 0xffffff, dark: 0x11111b)
  /// 16 % blue on the base.
  public static let blueWash = Shade(light: 0xcedbf5, dark: 0x2f364f)

  // MARK: Violet

  /// Darker than Latte's mauve in the light, to be read on its own wash.
  public static let violet = Shade(light: 0x7832d2, dark: 0xcba6f7)
  public static let violetFill = Shade(light: 0x8839ef, dark: 0xcba6f7)
  public static let onViolet = Shade(light: 0xeff1f5, dark: 0x11111b)
  /// 18 % mauve on the base.
  public static let violetWash = Shade(light: 0xdcd0f4, dark: 0x3d3652)
  /// Mauve on the base, 30 % in the light and 34 % in the dark. The 34 % that were
  /// drawn for the light leave ink a contrast of 4.3.
  public static let match = Shade(light: 0xd0baf3, dark: 0x594c72)

  // MARK: Warning and danger

  /// Latte's yellow, `#df8e1d`, made much darker in the light: its own contrast on
  /// paper is 2.3.
  public static let warning = Shade(light: 0x865511, dark: 0xfab387)
  /// A shade darker than Latte's red in the light, to be read on `raised`.
  public static let danger = Shade(light: 0xd00f38, dark: 0xf38ba8)
  /// Latte's red in both forms, because the system writes on it in white.
  public static let dangerFill = Shade(light: 0xd20f39, dark: 0xd20f39)
}
