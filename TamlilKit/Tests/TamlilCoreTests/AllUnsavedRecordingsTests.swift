import Foundation
import TamlilCore
import Testing

/// Specify saving and dismissing all Unsaved Recordings at once.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  private var transcript: Transcript { Transcript(segments: segments) }

  /// Open both on a Recording for each state there can be beside a running one: a file that is
  /// not audio, a finished one, the running one, a cancelled one, one that waits, and one that
  /// is not started. Each is called what it is, and the last is the newest.
  ///
  /// The `recognizer` has to hold its first Block, which keeps the running one so.
  private func openWithOneInEachState(
    hearing recognizer: FakeRecognizer
  ) async throws -> (Library<FakeRecognizer>, UnsavedRecordings<FakeRecognizer>) {
    let earlier = openUnsaved(beside: openLibrary())
    _ = try await share(brokenFile("unreadable"), to: earlier)
    _ = try await shareFinished("finished", level: 0.1, to: earlier)

    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    _ = try await share(recording("running", level: 0.2), to: unsaved)
    for await _ in recognizer.firstBlockHeld { break }
    let cancelled = try await share(recording("cancelled", level: 0.3), to: unsaved)
    unsaved.cancel(cancelled.id)
    _ = try await share(recording("waiting", level: 0.4), to: unsaved)
    _ = try await shareOnly(recording("not started", level: 0.5), to: unsaved)
    return (library, unsaved)
  }

  // MARK: Saving all

  /// Guard keeping everything in one go: each is an Entry in the state it was in and in the same
  /// order, what was under way goes on there, and only the file that is not audio is left.
  @Test func savesAllWhateverTheirState() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let (library, unsaved) = try await openWithOneInEachState(hearing: recognizer)
    let unreadable = try #require(unsaved.recordings.last)
    let shared = unsaved.recordings.dropLast()

    let reason = await unsaved.saveAll()

    #expect(reason == .notAllSaved([unreadable.id], .unreadableRecording))
    #expect(unsaved.recordings == [unreadable])
    #expect(library.entries.map(\.id) == shared.map(\.id))
    #expect(
      library.entries.map(\.name)
        == ["not started", "waiting", "cancelled", "running", "finished"])
    #expect(
      library.entries.map(\.state)
        == [.notStarted, .waiting, .cancelled, .transcribing, .finished])
    #expect(library.entries(in: nil) == library.entries)
    recognizer.letFirstBlockThrough()
    try await wait { !library.isUnderway }
    #expect(
      library.entries.map(\.state)
        == [.notStarted, .finished, .cancelled, .finished, .finished])
    #expect(recordingsHeard(by: recognizer) == [0.2, 0.4])
    #expect(openLibraryWithoutAModel().entries.map(\.id) == shared.map(\.id))
  }

  @Test func saysNothingWhenAllWereSaved() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    _ = try await shareFinished("one", level: 0.1, to: unsaved)
    _ = try await shareFinished("two", level: 0.2, to: unsaved)

    #expect(await unsaved.saveAll() == nil)

    #expect(unsaved.recordings.isEmpty)
    #expect(try unsavedFiles().isEmpty)
    #expect(await unsaved.saveAll() == nil)
    #expect(library.entries.map(\.name) == ["two", "one"])
  }

  /// Guard a full phone: they all stay as they were, and the free space is what is spoken of,
  /// also beside a file that could not be saved anyway.
  @Test func keepsThoseThatCannotBeSaved() async throws {
    defer { removeRoot() }
    let library = openLibrary(hearing: FakeRecognizer(hearing: segments))
    let unsaved = openUnsaved(beside: library)
    _ = try await shareFinished("one", level: 0.1, to: unsaved)
    _ = try await share(brokenFile(), to: unsaved)
    _ = try await shareFinished("two", level: 0.2, to: unsaved)
    let shared = unsaved.recordings
    let obstacle = root.appending(path: "Library")
    try? FileManager.default.removeItem(at: obstacle)
    try Data().write(to: obstacle)

    #expect(await unsaved.saveAll() == .notAllSaved(Set(shared.map(\.id)), .notSaved))

    #expect(unsaved.recordings == shared)
    #expect(library.entries.isEmpty)
    #expect(unsaved.transcript(of: shared[0].id) == transcript)
  }

  /// Guard one that is saved or dismissed by itself while the others are being saved: it is not
  /// saved twice, does not come back, and is nothing to be told of.
  @Test func savesTheRestWhenSomeAreSettledMeanwhile() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let saved = try await shareFinished("saved", level: 0.1, to: unsaved)
    let dismissed = try await shareFinished("dismissed", level: 0.2, to: unsaved)
    _ = try await shareFinished("rest", level: 0.3, to: unsaved)
    let long = try recording("long", level: 0.4, seconds: 10)

    // Each save waits for this, so that all of this is asked for before the first is done.
    let adding = Task { await library.add(long) }
    let single = Task { await unsaved.save(saved.id) }
    let all = Task { await unsaved.saveAll() }
    await Task.yield()
    try unsaved.dismiss(dismissed.id)
    _ = await (adding.value, single.value)
    let reason = await all.value

    #expect(reason == nil)
    #expect(unsaved.recordings.isEmpty)
    #expect(library.entries.map(\.name).sorted() == ["long", "rest", "saved"])
    #expect(try unsavedFiles().isEmpty)
  }

  // MARK: Dismissing all

  /// Guard the question: it counts the Recordings, and as texts those a person would be asked
  /// about one by one. Then everything goes, and nothing more is transcribed.
  @Test func dismissesAllForGood() async throws {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let (library, unsaved) = try await openWithOneInEachState(hearing: recognizer)
    let dismissal = try #require(unsaved.dismissalOfAll)
    #expect(dismissal.question == "Dismiss 6 Recordings?")
    #expect(
      dismissal.explanation
        == "Their audio and 2 texts will be removed from Tamlil. This can't be undone.")

    #expect(unsaved.dismissAll(in: dismissal) == nil)

    #expect(unsaved.recordings.isEmpty)
    #expect(unsaved.dismissalOfAll == nil)
    #expect(try unsavedFiles().isEmpty)
    recognizer.letFirstBlockThrough()
    try await wait { library.aheadCount == 0 }
    #expect(recordingsHeard(by: recognizer) == [0.2])
    #expect(try unsavedFiles().isEmpty)
    #expect(openUnsaved(beside: openLibraryWithoutAModel()).recordings.isEmpty)
  }

  /// Guard the words for one alone, which is called by its name, and for fewer texts. It is
  /// asked about even without a text.
  @Test func asksInTheWordsForHowManyThereAre() async throws {
    defer { removeRoot() }
    let waiting = openUnsaved(beside: openLibraryWithoutAModel())
    #expect(waiting.dismissalOfAll == nil)
    _ = try await share(recording("Memo", level: 0.1), to: waiting)
    #expect(waiting.dismissalOfAll.map { plain($0.question) } == "Dismiss “Memo”?")
    #expect(
      waiting.dismissalOfAll?.explanation
        == "Its audio will be removed from Tamlil. This can't be undone.")
    _ = try await share(recording("Talk", level: 0.2), to: waiting)
    #expect(waiting.dismissalOfAll?.question == "Dismiss 2 Recordings?")
    #expect(
      waiting.dismissalOfAll?.explanation
        == "Their audio will be removed from Tamlil. This can't be undone.")
    #expect(waiting.dismissAll(in: try #require(waiting.dismissalOfAll)) == nil)

    let finished = openUnsaved(beside: openLibrary())
    _ = try await shareFinished("Memo", to: finished)
    #expect(
      finished.dismissalOfAll?.explanation
        == "Its audio and text will be removed from Tamlil. This can't be undone.")
    _ = try await share(brokenFile(), to: finished)
    #expect(
      finished.dismissalOfAll?.explanation
        == "Their audio and 1 text will be removed from Tamlil. This can't be undone.")
  }

  /// Guard what the person was not asked about: the question is another once a Recording has
  /// arrived or has got its text, and agreeing to the old one leaves the new Recording alone.
  @Test func dismissesOnlyWhatWasAskedAbout() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let broken = try await share(brokenFile(), to: unsaved)
    let saved = try await shareFinished("saved", level: 0.1, to: unsaved)
    let asked = try #require(unsaved.dismissalOfAll)
    let later = try await shareFinished("later", level: 0.2, to: unsaved)
    _ = try await save(saved.id, of: unsaved)
    #expect(unsaved.dismissalOfAll != asked)

    #expect(unsaved.dismissAll(in: asked) == nil)

    #expect(unsaved.recordings == [later])
    #expect(!unsaved.recordings.contains { $0.id == broken.id })
    #expect(library.entries.map(\.id) == [saved.id])
  }

  /// Guard the person against a question that closes by itself while they read it: one that was
  /// waiting may start, and a text that is counted may be finished. It is out of date only once
  /// a text is there that it did not count, or a Recording comes or goes.
  @Test func asksOnWhileTheLineGoesOn() async throws {
    defer { removeRoot() }
    let waiting = openUnsaved(beside: openLibraryWithoutAModel())
    let id = try await share(recording("memo", level: 0.1), to: waiting).id
    let withoutText = try #require(waiting.dismissalOfAll)
    #expect(withoutText.holds(for: waiting.recordings))

    // Opened again, for it to start only now.
    let recognizer = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    let library = openLibrary(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    for await _ in recognizer.firstBlockHeld { break }
    #expect(unsaved.recordings.map(\.state) == [.transcribing])
    #expect(withoutText.holds(for: unsaved.recordings))
    let all = try #require(unsaved.dismissalOfAll)
    let one = try #require(recording(id, in: unsaved).dismissal)

    recognizer.letFirstBlockThrough()
    try await wait { isIdle(library, unsaved) }
    #expect(!withoutText.holds(for: unsaved.recordings))
    #expect(all.holds(for: unsaved.recordings))
    #expect(one.holds(for: unsaved.recordings))

    let later = try await share(brokenFile(), to: unsaved)
    #expect(!all.holds(for: unsaved.recordings))
    #expect(one.holds(for: unsaved.recordings))
    try unsaved.dismiss(later.id)
    #expect(all.holds(for: unsaved.recordings))
    try unsaved.dismiss(id)
    #expect(!all.holds(for: unsaved.recordings))
    #expect(!one.holds(for: unsaved.recordings))
  }

  /// Guard a dismissal that fails for one: the rest goes, and it is still there.
  @Test func keepsThoseThatCannotBeRemoved() async throws {
    defer { removeRoot() }
    let unsaved = openUnsaved(beside: openLibrary())
    let kept = try await shareFinished("kept", level: 0.1, to: unsaved)
    _ = try await shareFinished("gone", level: 0.2, to: unsaved)
    let folder = try #require(unsaved.audio(of: kept.id)).deletingLastPathComponent()
    let aside = root.appending(path: "Aside")
    try FileManager.default.moveItem(at: folder, to: aside)

    let reason = unsaved.dismissAll(in: try #require(unsaved.dismissalOfAll))

    #expect(reason == .notAllDismissed([kept.id]))
    #expect(unsaved.recordings == [kept])
    try FileManager.default.moveItem(at: aside, to: folder)
    try unsaved.dismiss(kept.id)
    #expect(try unsavedFiles().isEmpty)
  }

  // MARK: Selecting

  /// Guard Select All, which goes by what the Library lists: no Unsaved Recording is in that, and
  /// deleting a selection leaves them as they are.
  @Test func leavesThemOutOfWhatIsSelected() async throws {
    defer { removeRoot() }
    let library = openLibrary()
    let unsaved = openUnsaved(beside: library)
    let entry = try await addFinished("entry", level: 0.1, to: library)
    let shared = try await shareFinished("shared", level: 0.2, to: unsaved)
    #expect(library.entries(in: nil).map(\.id) == [entry.id])
    let all: Set = [entry.id, shared.id]
    #expect(library.deletion(entries: all, folders: []).entryCount == 1)

    try library.delete(entries: all, folders: [], keepingContents: false)

    #expect(library.entries.isEmpty)
    #expect(unsaved.recordings == [shared])
    #expect(try !unsavedFiles().isEmpty)
  }
}
