import TamlilCore

/// Hold the one player of the whole process, which every screen shows and which is
/// stopped before what is playing is deleted.
@MainActor
enum SharedPlayer {
  static let player = Player(audio: SystemAudio(), session: SystemAudioSession())
}
