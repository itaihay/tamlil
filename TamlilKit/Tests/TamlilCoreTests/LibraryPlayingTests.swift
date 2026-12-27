import Foundation
import Testing

import TamlilCore

/// Specify how the Recordings are played that are in the Library, and those that are not
/// saved.
///
/// They are part of `LibraryTests` so as to run one after another with the rest,
/// and share what those tests are made with.
extension LibraryTests {
  /// The player with what it is heard through.
  @MainActor
  private struct Listening {
    let audio = FakeAudio()
    let session = FakeAudioSession()
    let player: Player

    init() {
      audio.usualLength = 100
      player = Player(audio: audio, session: session, settings: freshSettings())
    }
  }

  private var transcript: Transcript { Transcript(segments: segments) }

  /// Play `entry` as its screen does.
  private func play(
    _ entry: Entry, of library: Library<FakeRecognizer>, with player: Player
  ) throws {
    player.play(.entry(entry.id), in: try #require(library.audio(of: entry.id)))
  }

  // MARK: Playing Entries

  @Test func offersTheAudioOfAnEntryInEveryState() async throws {
    defer { removeRoot() }
    let original = try recording("memo")
    let contents = try Data(contentsOf: original)
    var library = openLibraryWithoutAModel()
    let entry = try await add(original, to: library)

    func check(_ expected: Entry.State) throws {
      #expect(state(of: entry, in: library) == expected)
      let audio = try #require(library.audio(of: entry.id))
      #expect(try Data(contentsOf: audio) == contents)
    }

    try check(.waiting)
    library.cancel(entry.id)
    try check(.cancelled)

    let failing = FakeRecognizer(failingFirstStream: true)
    library = openLibrary(hearing: failing)
    library.tryAgain(entry.id)
    try await wait { !library.isUnderway }
    try check(.failed)

    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    library = openLibrary(hearing: recognizer)
    library.tryAgain(entry.id)
    for await _ in recognizer.firstBlockHeld { break }
    try check(.transcribing)
    let task = scheduler.launch()
    task.onExpiry?()
    try check(.interrupted)
    recognizer.letFirstBlockThrough()

    library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    library.tryAgain(entry.id)
    try await wait { !library.isUnderway }
    try check(.finished)

    #expect(library.audio(of: UUID()) == nil)
  }

  @Test func playsAnEntryWhileItIsBeingTranscribed() async throws {
    defer { removeRoot() }
    let listening = Listening()
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer, player: listening.player)
    let entry = try await add(recording("memo"), to: library)
    for await _ in recognizer.firstBlockHeld { break }

    try play(entry, of: library, with: listening.player)
    listening.audio.pass(7)
    listening.player.pause()
    listening.player.resume()
    #expect(state(of: entry, in: library) == .transcribing)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(library.transcript(of: entry.id) == transcript)
    #expect(listening.player.isPlaying(.entry(entry.id)))
    #expect(listening.player.place(in: .entry(entry.id)) == 7)
  }

  // MARK: Deleting what is playing

  @Test(arguments: [true, false])
  func stopsAnEntryThatIsDeleted(whilePlaying isPlaying: Bool) async throws {
    defer { removeRoot() }
    let listening = Listening()
    let library = openLibrary(player: listening.player)
    let entry = try await add(recording("memo"), to: library)
    try play(entry, of: library, with: listening.player)
    if !isPlaying { listening.player.pause() }

    try library.delete(entry.id)

    #expect(listening.player.current == nil)
    #expect(!listening.player.isPlaying)
    #expect(listening.audio.file == nil)
    #expect(!listening.session.isActive)
  }

  @Test func playsOnWhenAnotherEntryIsDeleted() async throws {
    defer { removeRoot() }
    let listening = Listening()
    let library = openLibrary(player: listening.player)
    let kept = try await add(recording("kept", level: 0.1), to: library)
    let deleted = try await add(recording("deleted", level: 0.2), to: library)
    try play(kept, of: library, with: listening.player)

    try library.delete(deleted.id)

    #expect(listening.player.isPlaying(.entry(kept.id)))
    #expect(listening.audio.openings.count == 1)
  }

  /// Guard a deletion that fails: the audio was let go of for it, but the person
  /// can go on where they were.
  @Test func keepsThePlaceInAnEntryThatCouldNotBeDeleted() async throws {
    defer { removeRoot() }
    let listening = Listening()
    let library = openLibrary(player: listening.player)
    let entry = try await add(recording("memo"), to: library)
    try await wait { !library.isUnderway }
    try play(entry, of: library, with: listening.player)
    listening.audio.pass(7)

    try withoutFiles(of: entry) {
      #expect(throws: (any Error).self) { try library.delete(entry.id) }
    }
    #expect(listening.audio.heard == nil)
    #expect(listening.player.current == .entry(entry.id))
    #expect(!listening.player.isPlaying)

    listening.player.resume()
    #expect(listening.audio.time == 7)
    #expect(listening.audio.heard == library.audio(of: entry.id))
  }

  @Test func stopsAnEntryThatIsDeletedWithItsFolder() async throws {
    defer { removeRoot() }
    let listening = Listening()
    let library = openLibrary(player: listening.player)
    let outer = try library.makeFolder(named: "Work", in: nil)
    let inner = try library.makeFolder(named: "Meetings", in: outer)
    let entry = try await add(recording("memo"), to: library)
    try library.move(entries: [entry.id], folders: [], to: inner)
    try play(entry, of: library, with: listening.player)
    #expect(listening.player.isPlaying)

    try library.deleteFolderKeepingContents(inner)
    #expect(listening.player.isPlaying(.entry(entry.id)))

    try library.deleteFolderWithContents(outer)
    #expect(listening.player.current == nil)
    #expect(listening.audio.file == nil)
  }

  // MARK: Unsaved Recordings

  /// Share a Recording and play it as its page does.
  private func shareAndPlay(
    in unsaved: UnsavedRecordings<FakeRecognizer>, with player: Player
  ) async throws -> UnsavedRecording.ID {
    let id = try await shareFinished(to: unsaved).id
    player.play(.unsaved(id), in: try #require(unsaved.audio(of: id)))
    return id
  }

  @Test(arguments: [true, false])
  func stopsAnUnsavedRecordingThatIsDismissed(whilePlaying isPlaying: Bool) async throws {
    defer { removeRoot() }
    let listening = Listening()
    let unsaved = openUnsaved(beside: openLibrary(player: listening.player))
    let id = try await shareAndPlay(in: unsaved, with: listening.player)
    if !isPlaying { listening.player.pause() }

    try unsaved.dismiss(id)

    #expect(listening.player.current == nil)
    #expect(listening.audio.file == nil)
    #expect(!listening.session.isActive)
  }

  /// Guard a save: what is heard goes on from the same place, now as the Entry, and what is
  /// paused stays so.
  @Test(arguments: [true, false])
  func playsOnFromTheEntryOfASavedRecording(whilePlaying isPlaying: Bool) async throws {
    defer { removeRoot() }
    let listening = Listening()
    let library = openLibrary(player: listening.player)
    let unsaved = openUnsaved(beside: library)
    let id = try await shareAndPlay(in: unsaved, with: listening.player)
    listening.audio.pass(7)
    if !isPlaying { listening.player.pause() }

    let entry = try await save(id, of: unsaved)

    #expect(listening.player.current == .entry(entry.id))
    #expect(listening.player.isPlaying == isPlaying)
    #expect(listening.player.place(in: .entry(entry.id)) == 7)
    #expect(listening.player.length(of: .entry(entry.id)) == 100)
    listening.player.resume()
    #expect(listening.audio.time == 7)
    #expect(listening.audio.heard == library.audio(of: entry.id))
    // Music from another app does not come back in between.
    #expect(listening.session.requests == [.activate])
  }

  /// Guard a save that fails: it is still where it was, and is heard from there.
  @Test func playsOnWhenTheRecordingCannotBeSaved() async throws {
    defer { removeRoot() }
    let listening = Listening()
    let unsaved = openUnsaved(beside: openLibrary(player: listening.player))
    let id = try await shareAndPlay(in: unsaved, with: listening.player)
    listening.audio.pass(7)
    try Data().write(to: root.appending(path: "Library"))

    #expect(await unsaved.save(id) == .failed(.notSaved))

    #expect(listening.player.isPlaying(.unsaved(id)))
    #expect(listening.audio.heard == unsaved.audio(of: id))
    #expect(listening.audio.openings.count == 1)
  }

  /// Guard the same for all of them at once: saving plays on, and dismissing stops.
  @Test(arguments: [true, false])
  func playsOnOrStopsWithAllUnsavedRecordings(whenSaved isSaved: Bool) async throws {
    defer { removeRoot() }
    let listening = Listening()
    let unsaved = openUnsaved(beside: openLibrary(player: listening.player))
    let id = try await shareAndPlay(in: unsaved, with: listening.player)
    _ = try await shareFinished("other", level: 0.2, to: unsaved)

    if isSaved {
      #expect(await unsaved.saveAll() == nil)
      #expect(listening.player.isPlaying(.entry(id)))
    } else {
      #expect(unsaved.dismissAll(in: try #require(unsaved.dismissalOfAll)) == nil)
      #expect(listening.player.current == nil)
      #expect(!listening.session.isActive)
    }
  }

  @Test func playsAnEntryOnWhenAnUnsavedRecordingIsDismissed() async throws {
    defer { removeRoot() }
    let listening = Listening()
    let library = openLibrary(player: listening.player)
    let entry = try await addFinished("kept", level: 0.1, to: library)
    let unsaved = openUnsaved(beside: library)
    try play(entry, of: library, with: listening.player)

    try unsaved.dismiss(try await shareFinished(level: 0.2, to: unsaved).id)

    #expect(listening.player.isPlaying(.entry(entry.id)))
  }
}
