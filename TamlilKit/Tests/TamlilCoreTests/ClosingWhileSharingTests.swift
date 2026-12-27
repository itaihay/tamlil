import Foundation
import TamlilCore
import Testing

/// Specify what becomes of a Recording that was shared when the app is closed before it is listed.
///
/// Here the app is closed by going on with a copy of what is on disk at that moment. What was
/// open keeps its own files, so nothing it still does can be seen in the copy.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  /// The app as it is opened on a copy of the files of another.
  private struct Reopened {
    let directory: URL
    let library: Library<FakeRecognizer>
    let unsaved: UnsavedRecordings<FakeRecognizer>

    /// Every file there is of the Unsaved Recordings.
    var unsavedFiles: [String] {
      let files = FileManager.default.enumerator(
        at: directory.appending(path: "Unsaved"), includingPropertiesForKeys: nil)
      return (files?.allObjects as? [URL] ?? []).filter { !$0.hasDirectoryPath }.map(\.path)
    }
  }

  /// Close the app whose files are in `directory` at this moment, and open it again.
  private func reopen(
    _ directory: URL? = nil, hearing recognizer: FakeRecognizer
  ) throws -> Reopened {
    let copy = root.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
    for name in ["Library", "Unsaved"] {
      let kept = (directory ?? root).appending(path: name)
      guard FileManager.default.fileExists(atPath: kept.path) else { continue }
      try FileManager.default.copyItem(at: kept, to: copy.appending(path: name))
    }
    let library = Library(
      directory: copy.appending(path: "Library"), model: modelID("1"),
      line: Line(scheduler: FakeScheduler()) { Transcriber(recognizer: recognizer) })
    return Reopened(
      directory: copy, library: library,
      unsaved: UnsavedRecordings(
        directory: copy.appending(path: "Unsaved"), library: library, container: root))
  }

  /// Wait until everything that was shared is listed and nothing is left to transcribe.
  private func settle(_ app: Reopened) async throws {
    try await wait { app.unsaved.arrivalsUnderway == 0 && isIdle(app.library, app.unsaved) }
  }

  /// Share `files`, and close the app at once, and again as the first of them is being looked
  /// at for the second time.
  private func closeTwice(
    sharing files: [URL], hearing recognizer: FakeRecognizer
  ) async throws -> Reopened {
    let unsaved = openUnsaved(beside: openLibraryWithoutAModel())
    for file in files { unsaved.receive(file, options: TranscriptionOptions()) }
    let again = try reopen(hearing: FakeRecognizer())
    // For it to begin, and get no further than that.
    await Task.yield()
    let last = try reopen(again.directory, hearing: recognizer)
    try await settle(last)
    return last
  }

  /// Guard the only copy there is of each: they are taken in at the next launch as they were
  /// shared, behind what was waiting and before what is shared then. No page opens for them.
  @Test func takesInWhatWasStillArrivingWhenTheAppWasClosed() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let unsaved = openUnsaved(beside: library)
    _ = try await add(recording("waiting", level: 0.1), to: library)
    let options = TranscriptionOptions(includesTimestamps: false)
    unsaved.receive(try recording("one", level: 0.2, seconds: 5), options: options)
    unsaved.receive(try recording("two", level: 0.3), options: TranscriptionOptions())
    unsaved.receive(try recording("three", level: 0.4), options: TranscriptionOptions())
    #expect(unsaved.arrivalsUnderway == 3)
    #expect(unsaved.recordings.isEmpty)
    let closing = Date()

    let recognizer = FakeRecognizer(hearing: segments)
    let app = try reopen(hearing: recognizer)
    app.unsaved.receive(try recording("four", level: 0.5), options: options)
    #expect(app.unsaved.arrivalsUnderway == 4)
    try await settle(app)

    let recordings = app.unsaved.recordings
    try #require(recordings.map(\.name) == ["four", "three", "two", "one"])
    #expect(recordings.map(\.state).allSatisfy { $0 == .finished })
    #expect(recordings.map(\.options.includesTimestamps) == [false, true, true, false])
    #expect(recordings.map(\.length) == [0.5, 0.5, 0.5, 5])
    #expect(recordings.map { $0.dateAdded <= closing } == [false, true, true, true])
    #expect(recordingsHeard(by: recognizer) == [0.1, 0.2, 0.3, 0.4, 0.5])
    #expect(app.unsaved.takeArrivals() == [.kept(recordings[0].id)])
    for recording in recordings { try app.unsaved.dismiss(recording.id) }
    #expect(app.unsavedFiles.isEmpty)
  }

  /// Guard a repeat among them, and one of what was there already.
  @Test func takesInARepeatOnceAfterTheAppWasClosed() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let unsaved = openUnsaved(beside: library)
    _ = try await add(recording("entry", level: 0.1), to: library)
    for (name, level) in [("one", Float(0.2)), ("same", 0.2), ("same as the entry", 0.1)] {
      unsaved.receive(try recording(name, level: level), options: TranscriptionOptions())
    }

    let app = try reopen(hearing: FakeRecognizer(hearing: segments))
    try await settle(app)

    try #require(app.unsaved.recordings.map(\.name) == ["one"])
    #expect(app.library.entries.map(\.name) == ["entry"])
    #expect(app.unsaved.takeArrivals().isEmpty)
    try app.unsaved.dismiss(app.unsaved.recordings[0].id)
    #expect(app.unsavedFiles.isEmpty)
  }

  /// Guard against a file that crashes the app as it is looked at doing so at every launch: the
  /// second time it is listed without that, and left until the person tries it again. The one
  /// behind it is not to blame.
  @Test func listsOneAsInterruptedThatWasBeingTakenInAgain() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments)
    let app = try await closeTwice(
      sharing: [recording("first", level: 0.1), recording("second", level: 0.2)],
      hearing: recognizer)

    try #require(app.unsaved.recordings.map(\.name) == ["second", "first"])
    #expect(app.unsaved.recordings.map(\.state) == [.finished, .interrupted])
    // Nothing was found out about it.
    #expect(app.unsaved.recordings.map(\.length) == [0.5, nil])
    #expect(recordingsHeard(by: recognizer) == [0.2])
    let untouched = try reopen(app.directory, hearing: recognizer)
    try await settle(untouched)
    #expect(untouched.unsaved.recordings == app.unsaved.recordings)
    #expect(recordingsHeard(by: recognizer) == [0.2])

    let id = app.unsaved.recordings[1].id
    app.unsaved.tryAgain(id)
    try await wait {
      isIdle(app.library, app.unsaved) && app.unsaved.recordings[1].length != nil
    }

    #expect(app.unsaved.recordings[1].length == 0.5)
    #expect(app.unsaved.transcript(of: id) == Transcript(segments: segments))
    #expect(try await arrival(of: recording("again", level: 0.1), in: app.unsaved) == .kept(id))
  }

  /// Guard saving one that nothing is known of: it is looked at first, since the person asks
  /// for it, and a file that is not audio stays out of the Library.
  @Test(arguments: [true, false])
  func looksAtAnInterruptedArrivalBeforeItIsSaved(asAudio isAudio: Bool) async throws {
    defer { removeRoot() }
    let app = try await closeTwice(
      sharing: [isAudio ? recording("memo") : brokenFile("memo")], hearing: FakeRecognizer())
    let shared = try #require(app.unsaved.recordings.first)
    #expect(shared.state == .interrupted)
    #expect(shared.canBeSaved)

    let reason = await app.unsaved.saveAll()

    if isAudio {
      #expect(reason == nil)
      #expect(app.unsaved.recordings.isEmpty)
      #expect(app.library.entries.map(\.id) == [shared.id])
      #expect(app.library.entries.map(\.state) == [.interrupted])
      #expect(app.library.entries.map(\.length) == [0.5])
      #expect(
        await app.library.add(try recording("again"))
          == .alreadySaved(app.library.entries[0]))
    } else {
      #expect(reason == .notAllSaved([shared.id], .unreadableRecording))
      #expect(app.library.entries.isEmpty)
      #expect(app.unsaved.recordings.map(\.standing) == [.unreadable])
      #expect(app.unsaved.recordings.map(\.state) == [.failed])
      #expect(!app.unsaved.recordings[0].canBeSaved)
    }
  }

  /// Guard audio that was shared once more before the first is looked at: it is still held once,
  /// and the person is led to the one that stays.
  @Test func leadsFromAnInterruptedArrivalToTheOneOfTheSameAudio() async throws {
    defer { removeRoot() }
    let app = try await closeTwice(sharing: [recording("first")], hearing: FakeRecognizer())
    let first = try #require(app.unsaved.recordings.first)
    let second = try await share(recording("second"), to: app.unsaved)
    #expect(second.id != first.id)

    app.unsaved.tryAgain(first.id)
    try await wait { !app.unsaved.arrivals.isEmpty }

    #expect(app.unsaved.takeArrivals() == [.kept(second.id)])
    #expect(app.unsaved.recordings.map(\.id) == [second.id])
  }
}
