import Foundation
import Testing

import TamlilCore

/// Specify how the Recordings that the Library keeps, and those shared from other
/// apps, are played.
///
/// They are part of `LibraryTests` so as to run one after another with the rest,
/// and share what those tests are made with.
extension LibraryTests {
  /// The player with what it is heard through, and the shared Recordings, which
  /// are held in the test's directory.
  @MainActor
  private struct Listening {
    let audio = FakeAudio()
    let session = FakeAudioSession()
    let player: Player
    let sharedRecordings: SharedRecordings

    init(in root: URL) {
      audio.usualLength = 100
      player = Player(audio: audio, session: session, settings: freshSettings())
      sharedRecordings = SharedRecordings(
        container: root.appending(path: "Container"),
        holding: root.appending(path: "Container/Held"), player: player)
    }

    /// Share `recording` to the app, and return the copy that its screen shows.
    func share(_ recording: URL) throws -> URL {
      sharedRecordings.receive(recording)
      return try #require(sharedRecordings.takeArrivals().first)
    }
  }

  private func exists(_ file: URL) -> Bool {
    FileManager.default.fileExists(atPath: file.path)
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
    let listening = Listening(in: root)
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
    let listening = Listening(in: root)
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
    let listening = Listening(in: root)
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
    let listening = Listening(in: root)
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
    let listening = Listening(in: root)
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

  // MARK: Closing a shared Recording

  @Test func stopsASharedRecordingThatWasNotSaved() throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let held = try listening.share(recording("memo"))
    listening.player.play(.shared(held), in: held)
    #expect(listening.audio.heard == held)

    listening.sharedRecordings.discard(held)

    #expect(listening.player.current == nil)
    #expect(listening.audio.file == nil)
    #expect(!exists(held))
  }

  /// Guard closing the screen in the middle of its Transcription, which still has
  /// the copy for a moment: the sound stops at once.
  @Test func stopsASharedRecordingWhoseTranscriptionIsStillEnding() async throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let held = try listening.share(recording("memo"))
    let transcription = listening.sharedRecordings.hold(held) {}
    listening.player.play(.shared(held), in: held)

    listening.sharedRecordings.discard(held)

    #expect(listening.player.current == nil)
    #expect(exists(held))
    await transcription.value
    #expect(!exists(held))
  }

  @Test(arguments: [true, false])
  func goesOnFromTheEntryOfASharedRecordingThatWasSaved(
    whilePlaying isPlaying: Bool
  ) async throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let library = openLibrary(player: listening.player)
    let held = try listening.share(recording("memo"))
    listening.player.play(.shared(held), in: held)
    listening.audio.pass(7)

    let addition = await listening.sharedRecordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      return
    }
    // Nothing changes while its screen is open.
    #expect(listening.audio.heard == held)
    if !isPlaying { listening.player.pause() }
    listening.sharedRecordings.discard(held)

    #expect(!exists(held))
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

  /// Guard a screen closed in the middle of a save: what is playing goes on, and
  /// from the Entry once there is one.
  @Test func goesOnFromTheEntryWhenTheSaveEndsAfterClosing() async throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let library = openLibrary(player: listening.player)
    let held = try listening.share(recording("memo"))
    listening.player.play(.shared(held), in: held)
    listening.audio.pass(7)

    let saving = listening.sharedRecordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library)
    listening.sharedRecordings.discard(held)
    #expect(listening.player.isPlaying(.shared(held)))
    #expect(exists(held))
    listening.audio.pass(2)
    _ = await saving.value

    let entry = try #require(library.entries.first)
    #expect(!exists(held))
    #expect(listening.player.isPlaying(.entry(entry.id)))
    #expect(listening.audio.heard == library.audio(of: entry.id))
    #expect(listening.audio.time == 9)
  }

  /// Guard stopping it while it is being saved: the save does not start it again.
  @Test func staysSilentWhenStoppedBeforeTheSaveEnds() async throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let library = openLibrary(player: listening.player)
    let held = try listening.share(recording("memo"))
    listening.player.play(.shared(held), in: held)
    listening.audio.pass(7)

    let saving = listening.sharedRecordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library)
    listening.sharedRecordings.discard(held)
    listening.player.stop()
    _ = await saving.value

    let entry = try #require(library.entries.first)
    #expect(listening.player.current == nil)
    #expect(listening.audio.file == nil)
    // Where it was stopped is not lost.
    #expect(listening.player.place(in: .entry(entry.id)) == 7)
  }

  @Test func stopsASharedRecordingWhoseSaveFailedAfterClosing() async throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let library = openLibrary(player: listening.player)
    let broken = root.appending(path: "broken.m4a")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("not audio".utf8).write(to: broken)
    let held = try listening.share(broken)
    listening.player.play(.shared(held), in: held)

    let saving = listening.sharedRecordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library)
    listening.sharedRecordings.discard(held)

    #expect(await saving.value == .failed(.unreadableRecording))
    #expect(listening.player.current == nil)
    #expect(listening.audio.file == nil)
    #expect(!exists(held))
  }

  /// Guard an Entry that was there before: the person did not save this Recording,
  /// so it stops, and the Entry keeps the place it had.
  @Test func stopsASharedRecordingThatTheLibraryHeldAlready() async throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let library = openLibrary(player: listening.player)
    let original = try recording("memo")
    let entry = try await add(original, to: library)
    try play(entry, of: library, with: listening.player)
    listening.audio.pass(3)
    let held = try listening.share(original)
    listening.player.play(.shared(held), in: held)
    listening.audio.pass(7)

    let addition = await listening.sharedRecordings.save(
      held, with: transcript, options: TranscriptionOptions(), to: library
    ).value
    guard case .alreadySaved = addition else {
      Issue.record("Expected the Entry there was, got \(addition)")
      return
    }
    listening.sharedRecordings.discard(held)

    #expect(listening.player.current == nil)
    #expect(!exists(held))
    #expect(listening.player.place(in: .entry(entry.id)) == 3)
  }

  @Test func playsAnEntryOnWhenASharedRecordingIsClosed() async throws {
    defer { removeRoot() }
    let listening = Listening(in: root)
    let library = openLibrary(player: listening.player)
    let entry = try await add(recording("kept", level: 0.1), to: library)
    try play(entry, of: library, with: listening.player)
    let held = try listening.share(recording("memo", level: 0.2))

    listening.sharedRecordings.discard(held)

    #expect(listening.player.isPlaying(.entry(entry.id)))
    #expect(!exists(held))
  }
}
