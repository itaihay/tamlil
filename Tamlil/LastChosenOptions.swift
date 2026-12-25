import Foundation
import TamlilCore

extension TranscriptionOptions {
  /// The options the person last started a Transcription with, which the next
  /// file starts out from and a shared Recording simply gets.
  ///
  /// The **Action** has a switch of its own and does not read these.
  static var lastChosen: TranscriptionOptions {
    get {
      guard let timestamps = UserDefaults.standard.object(forKey: timestampsKey) as? Bool
      else { return TranscriptionOptions() }
      return TranscriptionOptions(includesTimestamps: timestamps)
    }
    set { UserDefaults.standard.set(newValue.includesTimestamps, forKey: timestampsKey) }
  }

  private static let timestampsKey = "includesTimestamps"
}
