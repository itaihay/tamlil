import TamlilCore

/// Hold the one player of the whole process, which every screen shows and the
/// Library stops before it deletes what is playing.
@MainActor
enum SharedPlayer {
  static let player = Player(audio: SystemAudio(), session: SystemAudioSession())
}
