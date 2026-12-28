import Foundation

/// Show how far one Transcription has got, in the form the system reads. What is said of it
/// here goes for a Summary that a shortcut asked for as well.
///
/// A long-running intent is watched through a `Progress`, which a
/// Transcription cannot write to directly: it is neither `Sendable` nor
/// reached from the thread the recognizer decodes on. Updating a
/// `Progress`'s completed count is documented as safe from any thread,
/// though, and that is all this does, which is what the unchecked
/// conformance rests on.
public struct TranscriptionProgress: @unchecked Sendable {
  /// How finely the fraction processed is reported, the last of the units
  /// being reserved by `record(_:)`. A Transcription reports once per second
  /// of audio, so this is finer than any Recording's own reporting until it
  /// runs past two and a half hours. Steps are smaller than that while an Action
  /// waits its turn, or when Speaker Detection is to follow, since each is only a
  /// part of the whole.
  private static let units: Int64 = 10_000

  private let progress: Progress

  /// Take `progress` over as the whole of one Transcription, which has yet
  /// to process any of its Recording.
  public init(_ progress: Progress) {
    progress.totalUnitCount = Self.units
    progress.completedUnitCount = 0
    self.progress = progress
  }

  /// Record that `fraction` of the Recording, from 0 to 1, is processed.
  ///
  /// The last unit is never completed, however much of the Recording has
  /// been: once its final Block is in, the recognizer has still to turn what
  /// it heard into Segments, and a `Progress` the system reads as finished
  /// is one it may act on while that is still going. What tells the system
  /// the Action is over is the Action returning.
  public func record(_ fraction: Double) {
    let completed = Int64((fraction * Double(Self.units)).rounded())
    progress.completedUnitCount = min(completed, Self.units - 1)
  }
}
