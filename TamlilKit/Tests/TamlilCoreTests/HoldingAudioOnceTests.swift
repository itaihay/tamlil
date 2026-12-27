import Foundation
import TamlilCore
import Testing

/// Specify that Tamlil never holds the same audio twice, whether an Entry has it or an Unsaved
/// Recording: sharing it again leads to the one there is, and adding it saves that.
///
/// Two Recordings of one level and one length are the same audio here, whatever their names.
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var transcript: Transcript { Transcript(segments: segments) }

  private var withoutTimestamps: TranscriptionOptions {
    TranscriptionOptions(includesTimestamps: false)
  }

  private func startCount(of recognizer: FakeRecognizer) -> Int {
    recognizer.requests.count { $0 == .start }
  }

  /// Make a recognizer with which a Recording that is shared first can be brought to `state`
  /// by `bring(_:to:in:hearing:)`.
  private func recognizer(for state: Entry.State) -> FakeRecognizer {
    FakeRecognizer(
      hearing: segments, holdingFirstBlock: state != .failed && state != .finished,
      failingFirstStream: state == .failed)
  }

  /// Bring the one Recording that was shared to `state`. The recognizer is held if it is to be
  /// running, and free otherwise.
  private func bring(
    _ id: UnsavedRecording.ID, to state: Entry.State,
    in unsaved: UnsavedRecordings<FakeRecognizer>, hearing recognizer: FakeRecognizer
  ) async throws {
    if state != .failed, state != .finished {
      for await _ in recognizer.firstBlockHeld { break }
      if state == .cancelled { unsaved.cancel(id) }
      // The system ends the background task.
      if state == .interrupted { scheduler.launch().onExpiry?() }
      if state != .transcribing { recognizer.letFirstBlockThrough() }
    }
    try await wait { unsaved.recordings.first { $0.id == id }?.state == state }
  }

  // MARK: Sharing it again

  /// Guard a repeat of one that is not saved, under another name: it leads to that one, which
  /// stays as it is whatever its state, and nothing is transcribed, listed or left on disk.
  @Test(arguments: [Entry.State.transcribing, .finished, .failed, .cancelled, .interrupted])
  func leadsToTheUnsavedRecordingOfTheSameAudio(in state: Entry.State) async throws {
    defer { removeRoot() }
    let recognizer = recognizer(for: state)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("memo"), to: unsaved).id
    try await bring(id, to: state, in: unsaved, hearing: recognizer)
    let before = unsaved.recordings
    let files = try unsavedFiles().sorted()

    let again = try recording("renamed")
    #expect(try await arrival(of: again, in: unsaved, options: withoutTimestamps) == .kept(id))

    #expect(unsaved.recordings == before)
    #expect(try unsavedFiles().sorted() == files)
    #expect(!FileManager.default.fileExists(atPath: again.path))
    #expect(library.entries.isEmpty)
    if state == .transcribing { recognizer.letFirstBlockThrough() }
    if before[0].canBeTriedAgain { unsaved.tryAgain(id) }
    try await wait { isIdle(library, unsaved) }
    #expect(unsaved.transcript(of: id) == transcript)
    #expect(startCount(of: recognizer) == (before[0].canBeTriedAgain ? 2 : 1))
  }

  /// Guard a repeat of an Entry, whatever it is called by now and wherever it is, also once
  /// the app was closed.
  @Test func leadsToTheEntryOfTheSameAudio() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let work = try library.makeFolder(named: "Work", in: nil)
    let addition = await library.add(
      try recording("memo"), to: work, options: TranscriptionOptions())
    guard case .added(let entry) = addition else { throw CancellationError() }
    #expect(library.rename(entry.id, to: "Team meeting"))
    try await wait { !library.isUnderway }

    let recognizer = FakeRecognizer()
    let reopened = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: reopened)
    #expect(try await arrival(of: recording("shared"), in: unsaved) == .kept(entry.id))

    #expect(unsaved.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
    #expect(reopened.entries == library.entries)
    #expect(recognizer.requests.isEmpty)
  }

  /// Guard an Entry that has no Transcript, which can be tried again where the person lands.
  @Test func leadsToAnEntryThatWasCancelled() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let unsaved = openUnsaved(beside: library)
    let entry = try await add(recording("memo"), to: library)
    library.cancel(entry.id)

    #expect(try await arrival(of: recording("shared"), in: unsaved) == .kept(entry.id))

    #expect(unsaved.recordings.isEmpty)
    #expect(library.entries.map(\.state) == [.cancelled])
    #expect(library.entries[0].canBeTriedAgain)
  }

  /// Guard a second tap in the share sheet, before the first copy has been looked at, also of a
  /// file that is not audio.
  @Test(arguments: [true, false])
  func listsAFileOnceThatIsSharedTwiceInQuickSuccession(asAudio isAudio: Bool) async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let files = try ["one", "two"].map { name in
      isAudio ? try recording(name, seconds: 60) : try brokenFile(name)
    }

    for file in files { unsaved.receive(file, options: TranscriptionOptions()) }
    try await wait { unsaved.arrivals.count == 2 && isIdle(library, unsaved) }

    #expect(unsaved.recordings.map(\.name) == ["one"])
    let id = unsaved.recordings[0].id
    #expect(unsaved.takeArrivals() == [.kept(id), .kept(id)])
    #expect(startCount(of: recognizer) == (isAudio ? 1 : 0))
    try unsaved.dismiss(id)
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard a file that is shared while it is being added.
  @Test func leadsToTheEntryThatIsStillBeingAdded() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let unsaved = openUnsaved(beside: library)
    let file = try recording("added", seconds: 60)
    let copy = try recording("shared", seconds: 60)

    // Begun first, since both take their turns on the main actor.
    let addition = Task { await library.add(file) }
    let sharing = Task { try await arrival(of: copy, in: unsaved) }
    guard case .added(let entry) = await addition.value else { throw CancellationError() }

    #expect(try await sharing.value == .kept(entry.id))
    #expect(unsaved.recordings.isEmpty)
  }

  /// Guard audio that is gone, which is new again.
  @Test func listsAudioAgainThatWasDismissed() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibrary())
    let first = try await share(recording("memo"), to: unsaved)
    try unsaved.dismiss(first.id)

    let second = try await share(recording("memo"), to: unsaved)

    #expect(second.id != first.id)
    #expect(unsaved.recordings.map(\.id) == [second.id])
  }

  // MARK: Adding it

  /// Guard one that has its Transcript: there is nothing to wait for, and the Entry has all of
  /// it, in the Folder, with the options and under the name the person has just seen.
  @Test func savesTheTranscriptAndTheSummaryOfAnAddedFile() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום")
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let work = try library.makeFolder(named: "Work", in: nil)
    let id = try await shareFinished("AUD-0001", to: unsaved).id
    unsaved.summarize(id, description: nil)
    try await wait { unsaved.recordings[0].hasSummary }
    let picked = try recording("Team meeting")

    let file = try await library.examine(picked)
    #expect(file.existing == nil)
    #expect(file.length == 0.5)
    #expect(library.hasTranscript(of: file))
    #expect(library.aheadCount(of: file) == 0)
    let addition = await library.add(picked, to: work, options: withoutTimestamps)

    let entry = try entry(id, in: library)
    #expect(addition == .added(entry))
    #expect(entry.name == "Team meeting")
    #expect(entry.state == .finished)
    #expect(entry.options == withoutTimestamps)
    #expect(entry.openingLine == "בוקר טוב מה שלומך?")
    #expect(unsaved.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.entries == [entry])
      #expect(library.path(to: id) == [work])
      #expect(library.transcript(of: id) == transcript)
      #expect(library.summary(of: id)?.text == "סיכום")
    }
    #expect(library.aheadCount == 0)
    #expect(FileManager.default.fileExists(atPath: picked.path))
  }

  /// Guard a Summary that is still being made, which goes on in the Entry.
  @Test func takesASummaryBeingMadeAlongWithAnAddedFile() async throws {
    defer { removeRoot() }
    let writer = FakeWriter(writing: "סיכום", holding: true)
    let library = openLibrary(writingWith: writer)
    let unsaved = openUnsaved(beside: library)
    let id = try await shareFinished(to: unsaved).id
    unsaved.summarize(id, description: nil)
    for await _ in writer.held { break }

    let added = try await add(recording("added"), to: library)
    #expect(added.id == id)
    #expect(added.summaryText == "Summarizing 0%")
    writer.letThrough()
    try await wait { library.entries[0].hasSummary }

    #expect(library.summary(of: id)?.text == "סיכום")
    #expect(writer.requests.count == 1)
  }

  /// Guard one that waits: it keeps its place, and only what is before it is ahead.
  @Test func keepsThePlaceOfAnAddedFileThatWaits() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    _ = try await add(recording("running", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let cancelled = try await share(recording("cancelled", level: 0.2), to: unsaved)
    _ = try await share(recording("before", level: 0.3), to: unsaved)
    let shared = try await share(recording("shared", level: 0.4), to: unsaved)
    _ = try await share(recording("after", level: 0.5), to: unsaved)
    unsaved.cancel(cancelled.id)
    let picked = try recording("picked", level: 0.4)

    let file = try await library.examine(picked)
    #expect(!library.hasTranscript(of: file))
    #expect(library.aheadCount(of: file) == 2)
    #expect(library.aheadCount == 4)
    let added = try await add(picked, to: library)

    #expect(added.id == shared.id)
    #expect(added.state == .waiting)
    #expect(unsaved.recordings.map(\.name) == ["after", "before", "cancelled"])
    recognizer.letFirstBlockThrough()
    try await wait { isIdle(library, unsaved) }
    #expect(recordingsHeard(by: recognizer) == [0.1, 0.3, 0.4, 0.5])
    #expect(library.transcript(of: shared.id) == transcript)
  }

  /// Guard one that runs: it is not ahead of itself, and goes on in the Entry with its progress
  /// while its options change. Once it is finished, there is only to save it.
  @Test(arguments: [false, true])
  func goesOnWithAnAddedFileThatRuns(finishedBeforeItIsAdded isFinished: Bool) async throws {
    defer { removeRoot() }
    let text = LiveText(segments: [segments[0]])
    let recognizer = FakeRecognizer(
      hearing: segments, reporting: [text], holdingSecondBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("shared", level: 0.1, seconds: 45), to: unsaved).id
    try await wait { unsaved.recordings[0].progress > 0 }
    let running = try recording(id, in: unsaved)
    let behind = try await add(recording("behind", level: 0.2), to: library)
    let picked = try recording("picked", level: 0.1, seconds: 45)
    let file = try await library.examine(picked)
    #expect(!library.hasTranscript(of: file))
    #expect(library.aheadCount(of: file) == 0)

    if isFinished {
      recognizer.letSecondBlockThrough()
      try await wait { isIdle(library, unsaved) }
      #expect(library.hasTranscript(of: file))
    }
    let addition = await library.add(picked, options: withoutTimestamps)

    let entry = try entry(id, in: library)
    #expect(addition == .added(entry))
    #expect(entry.options == withoutTimestamps)
    #expect(entry.state == (isFinished ? .finished : .transcribing))
    if !isFinished {
      #expect(entry.progress == running.progress)
      #expect(entry.liveText == text)
      recognizer.letSecondBlockThrough()
      try await wait { isIdle(library, unsaved) }
    }
    #expect(startCount(of: recognizer) == 2)
    #expect(library.transcript(of: id) == transcript)
    #expect(library.entries.map(\.id).contains(behind.id))
    #expect(library.entries.first { $0.id == id }?.options == withoutTimestamps)
    #expect(try unsavedFiles().isEmpty)
  }

  /// Guard one that ended without a Transcript: adding it asks for one, behind all that is
  /// waiting, also when the app is closed before its turn.
  @Test(arguments: [Entry.State.failed, .cancelled, .interrupted])
  func transcribesAnAddedFileAgainAtTheEndOfTheLine(after state: Entry.State) async throws {
    defer { removeRoot() }
    let recognizer = recognizer(for: state)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("shared", level: 0.1), to: unsaved).id
    try await bring(id, to: state, in: unsaved, hearing: recognizer)
    try await wait { library.aheadCount == 0 }

    // Opened again, for the others to be waiting whatever the first recognizer does.
    let waiting = openLibraryWithoutAModel()
    let waitingUnsaved = openUnsaved(beside: waiting)
    _ = try await share(recording("one", level: 0.2), to: waitingUnsaved)
    _ = try await add(recording("two", level: 0.3), to: waiting)
    let picked = try recording("picked", level: 0.1)
    let file = try await waiting.examine(picked)
    #expect(!waiting.hasTranscript(of: file))
    #expect(waiting.aheadCount(of: file) == 2)

    let added = try await add(picked, to: waiting)
    #expect(added.id == id)
    #expect(added.state == .waiting)
    #expect(waitingUnsaved.recordings.map(\.name) == ["one"])

    let last = FakeRecognizer(hearing: segments)
    let reopened = openLibrary(hearing: last)
    let reopenedUnsaved = openUnsaved(beside: reopened)
    try await wait { isIdle(reopened, reopenedUnsaved) }
    #expect(recordingsHeard(by: last) == [0.2, 0.3, 0.1])
    #expect(reopened.transcript(of: id) == transcript)
  }

  /// Guard the end of the Line while the app stays open, and the count of what is ahead there.
  @Test func putsACancelledFileThatIsAddedBehindWhatIsWaiting() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    _ = try await add(recording("running", level: 0.1), to: library)
    for await _ in recognizer.firstBlockHeld { break }
    let shared = try await share(recording("shared", level: 0.2), to: unsaved)
    _ = try await share(recording("waiting", level: 0.3), to: unsaved)
    unsaved.cancel(shared.id)
    let picked = try recording("picked", level: 0.2)

    #expect(try await library.aheadCount(of: library.examine(picked)) == 2)
    #expect(try await add(picked, to: library).id == shared.id)
    recognizer.letFirstBlockThrough()
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.3, 0.2])
  }

  /// Guard one that waits for want of a speech model: those before it are ahead, those behind
  /// it are not, and adding it has the model asked for again.
  @Test func goesOnWithAnAddedFileThatHadNoSpeechModel() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    var isThere = false
    let library = Library(
      directory: root.appending(path: "Library"), model: modelID("1"),
      line: Line(scheduler: scheduler) {
        guard isThere else { throw TranscriptionFailure.modelUnavailable }
        return Transcriber(recognizer: recognizer)
      })
    let unsaved = openUnsaved(beside: library)
    for index in 1...3 {
      _ = try await share(recording("\(index)", level: Float(index) / 10), to: unsaved)
      // Until the Line has given up on it.
      try await wait { scheduler.withdrawals == index }
    }
    let picked = try recording("picked", level: 0.2)
    #expect(try await library.aheadCount(of: library.examine(picked)) == 1)

    isThere = true
    _ = try await add(picked, to: library)
    try await wait { isIdle(library, unsaved) }

    #expect(recordingsHeard(by: recognizer) == [0.1, 0.2, 0.3])
    #expect(library.entries.map(\.state) == [.finished])
  }

  /// Guard what becomes of the Recording while the person chooses the options: one that was
  /// dismissed is added as new, and one that was saved is there already.
  @Test(arguments: [false, true])
  func addsAFileWhoseRecordingIsNoLongerUnsaved(asItWasSaved isSaved: Bool) async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let unsaved = openUnsaved(beside: library)
    let shared = try await shareFinished(to: unsaved)
    let picked = try recording("picked")
    let file = try await library.examine(picked)
    #expect(library.hasTranscript(of: file))

    if isSaved {
      let entry = try await save(shared.id, of: unsaved)
      #expect(await library.add(picked) == .alreadySaved(entry))
    } else {
      try unsaved.dismiss(shared.id)
      #expect(!library.hasTranscript(of: file))
      #expect(library.aheadCount(of: file) == 0)
      let entry = try await add(picked, to: library)
      #expect(entry.id != shared.id)
      try await wait { !library.isUnderway }
      #expect(library.transcript(of: entry.id) == transcript)
    }
    #expect(library.entries.count == 1)
    #expect(unsaved.recordings.isEmpty)
  }

  /// Guard a full phone: it stays unsaved with all it has, and one that was cancelled does not
  /// start.
  @Test func staysUnsavedWhenItCannotBeAdded() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let unsaved = openUnsaved(beside: library)
    let id = try await share(recording("shared"), to: unsaved).id
    unsaved.cancel(id)
    let before = unsaved.recordings
    try Data().write(to: root.appending(path: "Library"))

    #expect(await library.add(try recording("picked")) == .failed(.notSaved))

    #expect(library.entries.isEmpty)
    #expect(unsaved.recordings == before)
  }

  /// Guard a file that is not audio, which is refused as if it had not been shared.
  @Test func refusesToAddASharedFileThatIsNotAudio() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let unsaved = openUnsaved(beside: library)
    let shared = try await share(brokenFile(), to: unsaved)
    let picked = try brokenFile("picked")

    await #expect(throws: AdditionFailure.unreadableRecording) {
      try await library.examine(picked)
    }
    #expect(await library.add(picked) == .failed(.unreadableRecording))

    #expect(unsaved.recordings == [shared])
  }
}
