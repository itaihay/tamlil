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

  /// Whether a finished Transcript would be lost if the person left the page now. A save goes
  /// on without the page.
  public var wouldLoseText: Bool {
    switch self {
    case .unknown, .notSaved: true
    case .saving, .saved, .alreadySaved: false
    }
  }

  /// Whether a Summary made on the page, or being made, would be lost if the person left it
  /// now. An Entry that was there before has the text, but does not take over the Summary.
  public var wouldLoseSummary: Bool {
    switch self {
    case .unknown, .notSaved, .alreadySaved: true
    case .saving, .saved: false
    }
  }

  /// Whether the button has something left to do. Saving is not offered while it may yet turn
  /// out to be the wrong button.
  public var canBeUsed: Bool {
    switch self {
    case .notSaved, .alreadySaved: true
    case .unknown, .saving, .saved: false
    }
  }

  /// Whether the button says that it is done, which has to be read although there is nothing
  /// left to tap.
  public var isDone: Bool { if case .saved = self { true } else { false } }

  /// The name of the button for it.
  public var buttonTitle: String {
    switch self {
    case .unknown, .notSaved: "Save to Library"
    case .saving: "Saving…"
    case .saved: "Saved to Library"
    case .alreadySaved: "Jump to Entry"
    }
  }

  /// The start of that name, for a bar that has no room for all of it.
  public var shortButtonTitle: String {
    switch self {
    case .unknown, .notSaved: "Save"
    case .saving: "Saving…"
    case .saved: "Saved"
    case .alreadySaved: "Jump"
    }
  }
}
