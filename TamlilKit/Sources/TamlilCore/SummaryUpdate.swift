/// Describe how far a Summary that is being made has got.
public struct SummaryUpdate: LineUpdate, Equatable {
  /// How much of the work is done, from 0 to 1, the writing included. It never goes back,
  /// and stays short of 1 until the Summary is there.
  public let fraction: Double

  /// What has been written of the Summary itself so far, or nothing while the text is
  /// still being read.
  public let text: String

  /// Describe a Summary of which `text` is written and `fraction` of the work is done.
  public init(fraction: Double, text: String = "") {
    self.fraction = fraction
    self.text = text
  }
}
