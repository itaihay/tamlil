import Foundation

/// Identify the exact speech model that made a Transcript.
///
/// Another version of a model can write different text, so the commit and the
/// variant are as much a part of its identity as its name (ADR 0004).
public struct ModelID: Codable, Hashable, Sendable {
  /// The model's Hugging Face repository, as `<owner>/<name>`.
  public let repository: String

  /// The commit of that repository the model's files are from.
  public let commit: String

  /// Which of the forms the repository offers was used, such as `int8`.
  public let variant: String

  /// Identify the `variant` of a model found in `repository` at `commit`.
  public init(repository: String, commit: String, variant: String) {
    self.repository = repository
    self.commit = commit
    self.variant = variant
  }
}
