/// Describe how far a Summary that is being made has got.
public struct SummaryUpdate: LineUpdate, Equatable {
  /// How much of the work is done, from 0 to 1, the writing included. It never goes back,
  /// and stays short of 1 until the Summary is there.
  public let fraction: Double

  /// Describe a Summary of which `fraction` of the work is done.
  public init(fraction: Double) {
    self.fraction = fraction
  }
}
