import Foundation
import TamlilCore

extension TranscriptionOptions {
  /// The options the person last started a Transcription with, which the next
  /// file and the next Recording that is not started begin with.
  ///
  /// The number of Speakers is not among them, and always begins as Automatic: that of one meeting
  /// says nothing about the next.
  ///
  /// The **Action** has a switch of its own and does not read these.
  static var lastChosen: TranscriptionOptions {
    get {
      var options = TranscriptionOptions()
      if let timestamps = UserDefaults.standard.object(forKey: timestampsKey) as? Bool {
        options.includesTimestamps = timestamps
      }
      if let speakers = UserDefaults.standard.object(forKey: speakersKey) as? Bool {
        options.detectsSpeakers = speakers
      }
      return options
    }
    set {
      UserDefaults.standard.set(newValue.includesTimestamps, forKey: timestampsKey)
      UserDefaults.standard.set(newValue.detectsSpeakers, forKey: speakersKey)
    }
  }

  private static let timestampsKey = "includesTimestamps"
  private static let speakersKey = "detectsSpeakers"
}
