import Foundation
import Observation

/// How large Transcripts are set, on top of the phone's own text size.
///
/// The cases go from the smallest to the largest, which is the order to offer them in.
/// Their names are what is saved, so they stay as they are.
public enum TextSize: String, CaseIterable, Sendable {
  case small
  case standard
  case large
  case larger
  case largest

  /// By how much the size and the line spacing of the text are multiplied, after the
  /// phone's text size has done its part.
  public var scale: Double {
    switch self {
    case .small: 0.85
    case .standard: 1
    case .large: 1.15
    case .larger: 1.3
    case .largest: 1.5
    }
  }

  /// The word a person picks it by.
  public var label: String {
    switch self {
    case .small: "Small"
    case .standard: "Standard"
    case .large: "Large"
    case .larger: "Larger"
    case .largest: "Largest"
    }
  }
}

/// Hold the size a person chose to read Transcripts in, which is one for all of them,
/// and remember it from one launch to the next.
@MainActor
@Observable
public final class TextSizeSetting {
  private static let key = "transcriptTextSize"

  /// The size, which is saved as soon as it is changed.
  public var size: TextSize {
    didSet { settings.set(size.rawValue, forKey: Self.key) }
  }

  private let settings: UserDefaults

  /// Take up the size that is saved in `settings`, or the standard one if there is
  /// none.
  public init(settings: UserDefaults = .standard) {
    self.settings = settings
    size = settings.string(forKey: Self.key).flatMap(TextSize.init) ?? .standard
  }
}
