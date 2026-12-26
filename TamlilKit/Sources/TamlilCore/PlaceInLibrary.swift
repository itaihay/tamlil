/// What is known of a shared Recording's place in the Library, which decides what its page
/// says of it and which button it offers.
public enum PlaceInLibrary: Equatable, Sendable {
  /// The Library has yet to be searched for it.
  case unknown

  case notSaved
  case saving

  /// The person saved it from its page, as this Entry.
  case saved(Entry.ID)

  /// This Entry was found to hold the same audio.
  case alreadySaved(Entry.ID)

  /// What the person has to know before they leave the page: that the Recording would be
  /// gone. It is `nil` once the Library holds it, and as long as it may turn out to.
  public var warning: String? {
    switch self {
    // A save may still fail.
    case .notSaved, .saving: "Not saved"
    case .unknown, .saved, .alreadySaved: nil
    }
  }

  /// The name of the button for it.
  public var buttonTitle: String {
    switch self {
    case .unknown, .notSaved: "Save to Library"
    case .saving: "Saving…"
    case .saved: "Saved to Library"
    case .alreadySaved: "Jump to Entry"
    }
  }
}
