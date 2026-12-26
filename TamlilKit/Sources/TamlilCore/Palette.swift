/// The values of Tamlil's colours, in the light and in the dark.
///
/// They are Catppuccin's own (https://github.com/catppuccin/palette), Latte in the
/// light and Mocha in the dark, or its accents mixed with its base for the washes.
/// Where one of them cannot be read as text, which takes a contrast of 4.5 to 1, a
/// darker value stands in for it, and says so.
///
/// For a person who turned on Increase Contrast, text and marks have a second pair, the
/// `high` ones: the same colours with as much black or white in them as it takes for a
/// contrast of 7 to 1, or of 3 to 1 for what is not text. Backgrounds stay as they are.
///
/// They are kept here, apart from the screens, so that `PaletteTests` can check
/// each pair of text and background. What each is for is said in the app's
/// `Theme`, which is where screens take their colours from.
public enum Palette {
  /// One colour in both of its forms, each as 0xRRGGBB.
  public struct Shade: Sendable {
    public let light: UInt32
    public let dark: UInt32

    /// The two with Increase Contrast.
    public let highLight: UInt32
    public let highDark: UInt32

    /// Those that are left out are the same as without Increase Contrast.
    public init(
      light: UInt32, dark: UInt32, highLight: UInt32? = nil, highDark: UInt32? = nil
    ) {
      self.light = light
      self.dark = dark
      self.highLight = highLight ?? light
      self.highDark = highDark ?? dark
    }
  }

  // MARK: Backgrounds

  public static let paper = Shade(light: 0xeff1f5, dark: 0x1e1e2e)
  public static let raised = Shade(light: 0xe6e9ef, dark: 0x181825)
  public static let cell = Shade(light: 0xeff1f5, dark: 0x313244)
  public static let fill = Shade(light: 0xdce0e8, dark: 0x313244)

  // MARK: Lines and marks

  public static let line = Shade(
    light: 0xccd0da, dark: 0x313244, highLight: 0x898b92, highDark: 0x696976)
  /// Mocha's surface 1 in the dark, where `line` is the colour of the cell.
  public static let cellLine = Shade(
    light: 0xccd0da, dark: 0x45475a, highLight: 0x898b92, highDark: 0x7b7c8a)
  public static let faint = Shade(
    light: 0x9ca0b0, dark: 0x6c7086, highLight: 0x5c5e68, highDark: 0x9d9fae)

  // MARK: Text

  public static let ink = Shade(
    light: 0x4c4f69, dark: 0xcdd6f4, highLight: 0x323445, highDark: 0xf0f3fc)
  /// Latte's subtext 1. Its subtext 0, `#6c6f85`, has a contrast of 4.4 on paper.
  public static let ink2 = Shade(
    light: 0x5c5f77, dark: 0xa6adc8, highLight: 0x444658, highDark: 0xbbc1d5)
  /// The same as `ink2` in the light, where nothing lighter can be read, and Mocha's
  /// overlay 2 in the dark. The overlay 0 of both is `faint`.
  public static let ink3 = Shade(
    light: 0x5c5f77, dark: 0x9399b2, highLight: 0x444658, highDark: 0xa4a9be)
  /// The line of a running Transcription that is still being spoken, on paper alone. As light
  /// as can be read there, for it to be told from what is finished.
  public static let unfinished = Shade(
    light: 0x696c83, dark: 0x9399b2, highLight: 0x444658, highDark: 0xa4a9be)
  /// A little darker than `ink2` in the light.
  public static let inkOnWash = Shade(
    light: 0x585b72, dark: 0xa6adc8, highLight: 0x3d3f4f, highDark: 0xc6cbdc)

  // MARK: Blue

  /// Latte's blue with 15 % black in the light, since the blue itself has a contrast
  /// of 4.3 on paper.
  ///
  /// The system's own controls take it from `AccentColor` in the app's
  /// `Assets.xcassets`, which has to hold the same values.
  public static let blue = Shade(
    light: 0x1a57d0, dark: 0x89b4fa, highLight: 0x123e94, highDark: 0xa9c8fb)
  public static let blueFill = Shade(
    light: 0x1e66f5, dark: 0x89b4fa, highLight: 0x1851c2)
  /// White in the light, since Latte's base has a contrast of 4.3 on its blue.
  public static let onBlue = Shade(light: 0xffffff, dark: 0x11111b)
  /// 16 % blue on the base.
  public static let blueWash = Shade(light: 0xcedbf5, dark: 0x2f364f)

  // MARK: Violet

  /// Darker than Latte's mauve in the light, to be read on its own wash.
  public static let violet = Shade(
    light: 0x7832d2, dark: 0xcba6f7, highLight: 0x542393, highDark: 0xdbc1f9)
  public static let violetFill = Shade(
    light: 0x8839ef, dark: 0xcba6f7, highLight: 0x672bb6)
  public static let onViolet = Shade(light: 0xeff1f5, dark: 0x11111b)
  /// 18 % mauve on the base.
  public static let violetWash = Shade(light: 0xdcd0f4, dark: 0x3d3652)
  /// Mauve on the base, 30 % in the light and 34 % in the dark. The 34 % that were
  /// drawn for the light leave ink a contrast of 4.3.
  public static let match = Shade(light: 0xd0baf3, dark: 0x594c72)

  // MARK: Warning and danger

  /// Latte's yellow, `#df8e1d`, made much darker in the light: its own contrast on
  /// paper is 2.3.
  public static let warning = Shade(
    light: 0x865511, dark: 0xfab387, highLight: 0x5f3c0c, highDark: 0xfab991)
  /// A shade darker than Latte's red in the light, to be read on `raised`.
  public static let danger = Shade(
    light: 0xd00f38, dark: 0xf38ba8, highLight: 0x9a0b29, highDark: 0xf7aec2)
  /// Latte's red in both forms, because the system writes on it in white.
  public static let dangerFill = Shade(
    light: 0xd20f39, dark: 0xd20f39, highLight: 0xb20d30, highDark: 0xb20d30)
}
