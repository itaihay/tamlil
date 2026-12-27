import Foundation
import TamlilCore
import Testing

/// Specify what becomes of the Recordings that are shared to Tamlil and that the person has
/// neither saved nor dismissed.
///
/// Closing and opening the app is a second Library and a second `UnsavedRecordings` made on
/// the same directories. They are part of `LibraryTests` for the reasons
/// `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var transcript: Transcript { Transcript(segments: segments) }

  /// Where the Unsaved Recordings of the test are.
  private var unsavedDirectory: URL { root.appending(path: "Unsaved") }

  /// Open the Unsaved Recordings beside `library`. Every file of the test is Tamlil's own,
  /// unless `container` says otherwise.
  func openUnsaved(
    beside library: Library<FakeRecognizer>, container: URL? = nil
  ) -> UnsavedRecordings<FakeRecognizer> {
    UnsavedRecordings(
      directory: unsavedDirectory, library: library, container: container ?? root)
  }

  /// Share `file` and return what became of it.
  func arrival(
    of file: URL, in unsaved: UnsavedRecordings<FakeRecognizer>,
    options: TranscriptionOptions = TranscriptionOptions()
  ) async throws -> Arrival {
    unsaved.receive(file, options: options)
    try await wait { !unsaved.arrivals.isEmpty }
    return try #require(unsaved.takeArrivals().first)
  }

  /// Share `file` and return the Unsaved Recording it became.
  func share(
    _ file: URL, to unsaved: UnsavedRecordings<FakeRecognizer>,
    options: TranscriptionOptions = TranscriptionOptions()
  ) async throws -> UnsavedRecording {
    let arrival = try await arrival(of: file, in: unsaved, options: options)
    guard case .kept(let id) = arrival else {
      Issue.record("Expected it to be kept, got \(arrival)")
      throw CancellationError()
    }
    return try recording(id, in: unsaved)
  }

  /// Share a Recording and return it once it has its Transcript.
  func shareFinished(
    _ name: String = "shared", level: Float = 0.5,
    to unsaved: UnsavedRecordings<FakeRecognizer>
  ) async throws -> UnsavedRecording {
    let id = try await share(recording(name, level: level), to: unsaved).id
    try await wait { unsaved.recordings.first { $0.id == id }?.state == .finished }
    return try recording(id, in: unsaved)
  }

  func recording(
    _ id: UnsavedRecording.ID, in unsaved: UnsavedRecordings<FakeRecognizer>
  ) throws -> UnsavedRecording {
    try #require(unsaved.recordings.first { $0.id == id })
  }

  /// Save the Unsaved Recording `id` and return its Entry.
  func save(
    _ id: UnsavedRecording.ID, of unsaved: UnsavedRecordings<FakeRecognizer>
  ) async throws -> Entry {
    let addition = await unsaved.save(id)
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(String(describing: addition))")
      throw CancellationError()
    }
    return entry
  }

  /// Write a file that is not audio.
  private func brokenFile(_ name: String = "notes") throws -> URL {
    let written = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data("not audio".utf8).write(to: written)
    return try rename(written, to: "\(name).m4a")
  }

  private func exists(_ file: URL) -> Bool {
    FileManager.default.fileExists(atPath: file.path)
  }

  /// Every file there is of the Unsaved Recordings.
  private func unsavedFiles() throws -> [String] {
    guard exists(unsavedDirectory) else { return [] }
    return try FileManager.default.subpathsOfDirectory(atPath: unsavedDirectory.path)
      .filter { path in
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(
          atPath: unsavedDirectory.appending(path: path).path, isDirectory: &isDirectory)
          && !isDirectory.boolValue
      }
  }

  // MARK: Arriving

  /// Guard the point of it all: what is shared is listed and transcribed without another
  /// word, and none of it is in the Library.
  @Test func listsAndTranscribesASharedRecording() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let unsaved = openUnsaved(beside: library)
    #expect(unsaved.recordings.isEmpty)

    let shared = try await share(recording("Team meeting", seconds: 1.5), to: unsaved)
    #expect(shared.name == "Team meeting")
    #expect(shared.length == 1.5)
    #expect(shared.openingLine == nil)
    #expect(abs(shared.dateAdded.timeIntervalSinceNow) < 60)
    try await wait { unsaved.recordings[0].state == .finished }

    #expect(unsaved.recordings.map(\.id) == [shared.id])
    #expect(unsaved.recordings[0].openingLine == "בוקר טוב מה שלומך?")
    #expect(unsaved.recordings[0].stateText == nil)
    #expect(unsaved.transcript(of: shared.id) == transcript)
    #expect(library.entries.isEmpty)
    #expect(library.isEmpty)
  }

  /// Guard against copies piling up unseen: the system never deletes what it delivers into
  /// the app's container.
  @Test func movesACopyTheSystemDelivered() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibrary())
    let delivered = try recording("memo")
    let contents = try Data(contentsOf: delivered)

    unsaved.receive(delivered, options: TranscriptionOptions())
    // At once, since nobody says how long it stays there.
    #expect(!exists(delivered))
    try await wait { !unsaved.recordings.isEmpty }

    let audio = try #require(unsaved.audio(of: unsaved.recordings[0].id))
    #expect(try Data(contentsOf: audio) == contents)
  }

  /// Guard a person's own file, which outlasts even the dismissal.
  @Test func copiesAnOriginalAndNeverDeletesIt() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(
      beside: openLibrary(), container: root.appending(path: "Container"))
    let original = try recording("memo")

    let shared = try await shareFinished(original, to: unsaved)
    #expect(exists(original))
    try unsaved.dismiss(shared.id)

    #expect(exists(original))
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard two Recordings that share a name, as voice messages often do, and the order of the
  /// list, also once it has been read back.
  @Test func listsTheNewestFirstAndKeepsThoseOfOneNameApart() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let first = try await shareFinished("audio", level: 0.1, to: unsaved)
    let second = try await shareFinished("audio", level: 0.2, to: unsaved)
    let third = try await shareFinished("other", level: 0.3, to: unsaved)

    #expect(unsaved.recordings.map(\.id) == [third.id, second.id, first.id])
    #expect(openUnsaved(beside: openLibraryWithoutAModel()).recordings == unsaved.recordings)
    try unsaved.dismiss(second.id)
    #expect(unsaved.recordings.map(\.name) == ["other", "audio"])
  }

  /// Guard the options: they are those it was shared with, until they are changed for it.
  @Test func keepsTheOptionsItWasSharedWithUntilTheyAreChanged() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let shared = try await share(
      recording("memo"), to: unsaved, options: TranscriptionOptions(includesTimestamps: false))
    #expect(!shared.options.includesTimestamps)
    try await wait { unsaved.recordings[0].state == .finished }
    #expect(
      !openUnsaved(beside: openLibraryWithoutAModel()).recordings[0].options.includesTimestamps)

    unsaved.includeTimestamps(true, in: shared.id)

    #expect(unsaved.recordings[0].options.includesTimestamps)
    #expect(
      openUnsaved(beside: openLibraryWithoutAModel()).recordings[0].options.includesTimestamps)
  }

  /// Guard the rule for now: what is shared while the Line is busy is turned away, and nothing
  /// is left of it, not even of one that arrives right behind another.
  @Test func refusesARecordingSharedWhileTheLineIsBusy() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let unsaved = openUnsaved(beside: openLibrary(hearing: recognizer))

    unsaved.receive(try recording("one", level: 0.1), options: TranscriptionOptions())
    unsaved.receive(try recording("two", level: 0.2), options: TranscriptionOptions())
    try await wait { unsaved.arrivals.count == 2 }

    #expect(unsaved.recordings.map(\.name) == ["one"])
    #expect(unsaved.takeArrivals() == [.kept(unsaved.recordings[0].id), .refused])
    #expect(unsaved.arrivals.isEmpty)
    recognizer.letFirstBlockThrough()
    try await wait { unsaved.recordings[0].state == .finished }
    // Its audio, its details and its Transcript.
    #expect(try unsavedFiles().count == 3)
  }

  /// Guard a full phone: the person is told by name, nothing is listed, and nothing is left.
  @Test func listsNothingWhenTheRecordingCannotBeKept() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibrary())
    let delivered = try recording("memo")
    try Data().write(to: unsavedDirectory)

    #expect(try await arrival(of: delivered, in: unsaved) == .notKept(name: "memo"))

    #expect(unsaved.recordings.isEmpty)
    #expect(!exists(delivered))
    let missing = root.appending(path: "Files/missing.m4a")
    #expect(try await arrival(of: missing, in: unsaved) == .notKept(name: "missing"))
  }

  /// Guard a file that is not audio: it is listed with the reason, which outlasts the app, and
  /// can only be dismissed.
  @Test func listsAFileThatIsNotAudioAsFailed() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer()
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(brokenFile(), to: unsaved).id

    for unsaved in [unsaved, openUnsaved(beside: openLibraryWithoutAModel())] {
      let shared = try recording(id, in: unsaved)
      #expect(shared.state == .failed)
      #expect(shared.stateText == "Failed")
      #expect(shared.standing == .unreadable)
      #expect(!shared.canBeTriedAgain)
      #expect(!shared.canBeSaved)
      #expect(shared.dismissal == nil)
      unsaved.tryAgain(id)
      #expect(try recording(id, in: unsaved).state == .failed)
      #expect(await unsaved.save(id) == nil)
    }

    #expect(recognizer.requests.isEmpty)
    #expect(library.entries.isEmpty)
    try unsaved.dismiss(id)
    #expect(try unsavedFiles().isEmpty)
  }

  // MARK: The Transcription

  /// Guard a Transcription that fails on audio that can be read: another try may do.
  @Test func offersToTryAgainAfterAFailure() async throws {
    defer { removeRoot() }
    let library = openLibrary(
      hearing: FakeRecognizer(hearing: segments, failingFirstStream: true))
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("memo"), to: unsaved).id
    try await wait { unsaved.recordings[0].state == .failed }

    #expect(unsaved.recordings[0].canBeTriedAgain)
    #expect(unsaved.recordings[0].standing == Entry.State.failed.standing)
    unsaved.tryAgain(id)
    try await wait { unsaved.recordings[0].state == .finished }

    #expect(unsaved.transcript(of: id) == transcript)
  }

  /// Guard what is seen of a running one, which goes on whatever page is open.
  @Test func tellsHowFarARunningOneIs() async throws {
    defer { removeRoot() }
    let text = LiveText(segments: [segments[0]])
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [text], holdingSecondBlock: true)
    let unsaved = openUnsaved(beside: openLibrary(hearing: recognizer))
    _ = try await share(recording("memo", seconds: 45), to: unsaved)

    try await wait { unsaved.recordings[0].progress > 0 }

    #expect(unsaved.recordings[0].state == .transcribing)
    #expect(unsaved.recordings[0].liveText == text)
    #expect(unsaved.recordings[0].stateText?.hasPrefix("Running ") == true)
    recognizer.letSecondBlockThrough()
    try await wait { unsaved.recordings[0].state == .finished }
  }

  /// Guard cancelling, which keeps the Recording, and trying again, which goes ahead of the
  /// Entries that are waiting.
  @Test func triesACancelledOneAgainAheadOfWhatIsWaiting() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let shared = try await share(recording("shared", level: 0.1), to: unsaved)
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await add(recording("one", level: 0.2), to: library)
    _ = try await add(recording("two", level: 0.3), to: library)

    unsaved.cancel(shared.id)
    #expect(unsaved.recordings.map(\.stateText) == ["Cancelled"])
    #expect(
      openUnsaved(beside: openLibraryWithoutAModel()).recordings.map(\.state) == [.cancelled])
    unsaved.tryAgain(shared.id)
    #expect(unsaved.recordings.map(\.state) == [.waiting])
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway && unsaved.recordings[0].state == .finished }

    #expect(levelsHeard(by: recognizer) == [0.1, 0.1, 0.2, 0.3])
  }

  // MARK: Closing the app

  /// Guard deciding tomorrow: everything is there after a restart, and nothing is transcribed
  /// again.
  @Test func isStillThereAfterARestart() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(
      beside: openLibrary(hearing: FakeRecognizer(hearing: segments)))
    let shared = try await shareFinished(to: unsaved)

    let recognizer = FakeRecognizer()
    let reopened = openUnsaved(beside: openLibrary(hearing: recognizer))

    #expect(reopened.recordings == [shared])
    #expect(reopened.transcript(of: shared.id) == transcript)
    #expect(exists(try #require(reopened.audio(of: shared.id))))
    try await Task.sleep(for: .milliseconds(50))
    #expect(recognizer.requests.isEmpty)
  }

  /// Guard against a file that crashes the app at every launch.
  @Test func marksOneThatWasRunningAsInterrupted() async throws {
    defer { removeRoot() }
    let closed = FakeRecognizer(holdingFirstBlock: true)
    let id = try await share(
      recording("memo"), to: openUnsaved(beside: openLibrary(hearing: closed))
    ).id
    for await _ in closed.firstBlockHeld { break }

    let recognizer = FakeRecognizer(hearing: segments)
    let unsaved = openUnsaved(beside: openLibrary(hearing: recognizer))
    #expect(unsaved.recordings.map(\.state) == [.interrupted])
    try await Task.sleep(for: .milliseconds(50))
    #expect(recognizer.requests.isEmpty)
    closed.letFirstBlockThrough()

    unsaved.tryAgain(id)
    try await wait { unsaved.recordings[0].state == .finished }
    #expect(unsaved.transcript(of: id) == transcript)
  }

  /// Guard one that waits for want of a speech model: it goes on by itself at the next launch.
  @Test func goesOnWithOneThatWasWaiting() async throws {
    defer { removeRoot() }
    let id = try await share(
      recording("memo"), to: openUnsaved(beside: openLibraryWithoutAModel())
    ).id

    let unsaved = openUnsaved(
      beside: openLibrary(hearing: FakeRecognizer(hearing: segments)))
    #expect(unsaved.recordings.map(\.state) == [.waiting])
    try await wait { unsaved.recordings[0].state == .finished }

    #expect(unsaved.transcript(of: id) == transcript)
  }

  // MARK: Dismissing

  /// Guard that nothing is left of a finished one, and what is asked before.
  @Test func dismissesAFinishedOneForGood() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibrary())
    let shared = try await shareFinished("Memo", to: unsaved)
    let dismissal = try #require(shared.dismissal)
    #expect(plain(dismissal.question) == "Dismiss “Memo”?")
    #expect(
      dismissal.explanation
        == "It isn't saved to the Library. Its audio and transcript will be removed from "
        + "Tamlil. This can't be undone.")

    try unsaved.dismiss(shared.id)

    #expect(unsaved.recordings.isEmpty)
    #expect(unsaved.audio(of: shared.id) == nil)
    #expect(try unsavedFiles().isEmpty)
    #expect(openUnsaved(beside: openLibraryWithoutAModel()).recordings.isEmpty)
  }

  /// Guard one that is running: it is asked about, stops, and lets the next in the Line start.
  @Test func dismissesARunningOneAndStartsTheNext() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("Memo", level: 0.1), to: unsaved).id
    for await _ in recognizer.firstBlockHeld { break }
    _ = try await add(recording("next", level: 0.2), to: library)
    #expect(
      unsaved.recordings[0].dismissal?.explanation
        == "It is still being transcribed. Its audio and text will be removed from Tamlil. "
        + "This can't be undone.")

    try unsaved.dismiss(id)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }

    #expect(unsaved.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
    #expect(library.entries.map(\.state) == [.finished])
  }

  /// Guard against a question about nothing.
  @Test func asksNothingBeforeDismissingOneWithoutText() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibraryWithoutAModel())
    let shared = try await share(recording("memo"), to: unsaved)
    #expect(shared.state == .waiting)
    #expect(shared.dismissal == nil)

    unsaved.cancel(shared.id)
    #expect(unsaved.recordings[0].state == .cancelled)
    #expect(unsaved.recordings[0].dismissal == nil)
    try unsaved.dismiss(shared.id)

    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard a dismissal that fails: it is still there, and so is all it had.
  @Test func keepsOneThatCannotBeRemoved() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(
      beside: openLibrary(hearing: FakeRecognizer(hearing: segments)))
    let shared = try await shareFinished(to: unsaved)
    let aside = root.appending(path: "Aside")
    try FileManager.default.moveItem(at: unsavedDirectory, to: aside)
    #expect(throws: (any Error).self) { try unsaved.dismiss(shared.id) }
    try FileManager.default.removeItem(at: unsavedDirectory)
    try FileManager.default.moveItem(at: aside, to: unsavedDirectory)

    #expect(unsaved.recordings == [shared])
    #expect(unsaved.transcript(of: shared.id) == transcript)
  }

  // MARK: Saving

  /// Guard the whole path: the Entry has all there was, under the same id, for a page that is
  /// open to go on showing it, and nothing is transcribed again or left behind.
  @Test func makesAnEntryOfAFinishedOne() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    try library.makeFolder(named: "Work", in: nil)
    let unsaved = openUnsaved(beside: library)
    let file = try recording("Team meeting", seconds: 1.5)
    let contents = try Data(contentsOf: file)
    let shared = try await shareFinished(file, to: unsaved)
    unsaved.includeTimestamps(false, in: shared.id)
    let requests = recognizer.requests
    let fileNumber = try number(of: unsaved.audio(of: shared.id))
    try await Task.sleep(for: .milliseconds(20))
    let before = Date()

    let entry = try await save(shared.id, of: unsaved)

    #expect(unsaved.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
    #expect(entry.id == shared.id)
    #expect(entry.name == "Team meeting")
    #expect(entry.state == .finished)
    #expect(entry.length == 1.5)
    #expect(entry.openingLine == "בוקר טוב מה שלומך?")
    #expect(!entry.options.includesTimestamps)
    // It is the same file, and not a copy, for which a full phone may have no room.
    #expect(try number(of: library.audio(of: entry.id)) == fileNumber)
    // It is dated when it was saved, and not when it arrived.
    #expect(entry.dateAdded >= before)
    #expect(library.entries(in: nil) == [entry])
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.entries == [entry])
      #expect(library.transcript(of: entry.id) == transcript)
      #expect(try Data(contentsOf: #require(library.audio(of: entry.id))) == contents)
    }
    #expect(recognizer.requests == requests)
    #expect(openUnsaved(beside: openLibraryWithoutAModel()).recordings.isEmpty)
  }

  /// Guard "No speech found.": its audio may be just what the person wants to keep.
  @Test func savesARecordingWithNoSpeechInIt() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)

    let entry = try await save(shareFinished("silence", to: unsaved).id, of: unsaved)

    #expect(entry.state == .finished)
    #expect(library.transcript(of: entry.id) == Transcript(segments: []))
  }

  /// Guard a save that fails: it stays as it was, and can be tried again.
  @Test func staysUnsavedWhenSavingFails() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let unsaved = openUnsaved(beside: library)
    let shared = try await shareFinished(to: unsaved)
    let obstacle = root.appending(path: "Library")
    try? FileManager.default.removeItem(at: obstacle)
    try Data().write(to: obstacle)

    #expect(await unsaved.save(shared.id) == .failed(.notSaved))
    #expect(library.entries.isEmpty)
    #expect(unsaved.recordings == [shared])
    #expect(unsaved.transcript(of: shared.id) == transcript)

    try FileManager.default.removeItem(at: obstacle)
    _ = try await save(shared.id, of: unsaved)
    #expect(library.transcript(of: shared.id) == transcript)
  }

  /// Guard an app that is closed when the Entry is there and the Unsaved Recording not yet
  /// gone: it is held once afterwards, and nothing of it is lost.
  @Test func isHeldOnceWhenTheAppWasClosedInTheMiddleOfASave() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let unsaved = openUnsaved(beside: library)
    let shared = try await shareFinished(to: unsaved)
    let aside = root.appending(path: "Aside")
    try FileManager.default.copyItem(at: unsavedDirectory, to: aside)
    let entry = try await save(shared.id, of: unsaved)
    try FileManager.default.removeItem(at: unsavedDirectory)
    try FileManager.default.moveItem(at: aside, to: unsavedDirectory)

    let reopened = openLibraryWithoutAModel()
    #expect(openUnsaved(beside: reopened).recordings.isEmpty)

    #expect(try unsavedFiles().isEmpty)
    #expect(reopened.entries == [entry])
    #expect(reopened.transcript(of: entry.id) == transcript)
    #expect(exists(try #require(reopened.audio(of: entry.id))))
  }

  /// Guard the Entry there is, which here has yet to be transcribed: saving the same audio
  /// adds nothing to it, and leaves the Recording unsaved.
  @Test func addsNothingToAnEntryOfTheSameAudio() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let unsaved = openUnsaved(beside: library)
    let shared = try await shareFinished("shared", to: unsaved)
    let entry = try await addFinished("memo", to: library)

    #expect(await unsaved.save(shared.id) == .alreadySaved(entry))

    #expect(library.entries == [entry])
    #expect(unsaved.recordings == [shared])
  }

  /// Guard a tap that comes twice, and a save that is asked for as the Recording is dismissed.
  @Test func savesOnceAndNothingThatIsGone() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let shared = try await shareFinished(to: unsaved)

    async let first = unsaved.save(shared.id)
    async let second = unsaved.save(shared.id)
    let additions = await [first, second]
    #expect(additions.count { $0 == nil } == 1)
    #expect(library.entries.count == 1)

    let other = try await shareFinished("other", level: 0.1, to: unsaved)
    async let saving = unsaved.save(other.id)
    try unsaved.dismiss(other.id)
    let addition = await saving
    // Whichever came first, it is not in both places, nor half in one.
    #expect(library.entries.count == (addition == nil ? 1 : 2))
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard saving before there is a Transcript, which has to wait for it.
  @Test func savesNoneThatHasNoTranscriptYet() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let unsaved = openUnsaved(beside: library)
    let shared = try await share(recording("memo"), to: unsaved)
    #expect(!shared.canBeSaved)

    #expect(await unsaved.save(shared.id) == nil)

    #expect(library.entries.isEmpty)
    #expect(unsaved.recordings == [shared])
  }

  // MARK: Helpers

  private func shareFinished(
    _ file: URL, to unsaved: UnsavedRecordings<FakeRecognizer>
  ) async throws -> UnsavedRecording {
    let id = try await share(file, to: unsaved).id
    try await wait { unsaved.recordings.first { $0.id == id }?.state == .finished }
    return try recording(id, in: unsaved)
  }

  /// Return the number by which the disk knows `file`, whatever its path.
  private func number(of file: URL?) throws -> UInt64 {
    let attributes = try FileManager.default.attributesOfItem(atPath: #require(file).path)
    return try #require(attributes[.systemFileNumber] as? NSNumber).uint64Value
  }

  /// Leave out the marks that keep a name apart from the text around it.
  private func plain(_ text: String) -> String {
    text.filter { $0 != "\u{2068}" && $0 != "\u{2069}" }
  }
}
