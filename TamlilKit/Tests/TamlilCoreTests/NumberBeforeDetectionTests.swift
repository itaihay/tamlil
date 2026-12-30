import Foundation
import TamlilCore
import Testing

/// Specify the number of Speakers that a person chooses before they are detected: with the options
/// of a Recording, or when they ask for its Speakers later.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  /// Where the Transcription of an Unsaved Recording stands when its file is added.
  enum Holding: Sendable {
    case notStarted
    case waiting
    case running
    case failed
    case cancelled
  }

  private func detecting(atMost limit: Int?) -> TranscriptionOptions {
    TranscriptionOptions(detectsSpeakers: true, speakerLimit: limit)
  }

  /// Who is heard in each line of the meeting of three people who are taken for six, by number.
  private var asThree: [Int] { [1, 2, 3, 1, 2, 3] }
  private var asSix: [Int] { [1, 2, 3, 4, 5, 6] }

  private func numbers(of id: UUID, in keeper: any RecordingKeeper) -> [Int] {
    keeper.transcript(of: id)?.lines(labelledBy: keeper.labelling(of: id))
      .compactMap { $0.speaker?.number } ?? []
  }

  private func openMeeting(
    hearing recognizer: FakeRecognizer? = nil, speakers: FakeSpeakers = Meeting.speakers()
  ) -> Library<FakeRecognizer> {
    openLibrary(
      hearing: recognizer ?? FakeRecognizer(hearing: Meeting.segments), speakers: speakers,
      stretchLength: 10)
  }

  private func meeting(_ name: String = "meeting") throws -> URL {
    try recording(name, seconds: 30)
  }

  private func add(
    _ recording: URL, to library: Library<FakeRecognizer>, atMost limit: Int?
  ) async throws -> Entry {
    let addition = await library.add(recording, options: detecting(atMost: limit))
    guard case .added(let entry) = addition else {
      Issue.record("Expected a new Entry, got \(addition)")
      throw CancellationError()
    }
    return entry
  }

  /// Leave a finished Entry on disk for whose Speakers nobody asked, and return its id.
  private func keepUnlabelled() async throws -> Entry.ID {
    let library = openMeeting()
    let id = try await add(meeting(), to: library).id
    try await wait { !library.isUnderway }
    return id
  }

  /// Let all parts of a meeting through that `speakers` hold.
  private func letThrough(_ speakers: FakeSpeakers) { for _ in 0..<3 { speakers.letThrough() } }

  // MARK: - With the options

  /// Guard the point of it: the first labels follow the number, and the list has it as chosen, also
  /// after a restart. Automatic gives what is found without a number, with nothing searched again.
  @Test func labelsANewRecordingByTheNumber() async throws {
    defer { removeRoot() }
    let engine = Meeting.speakers()
    let library = openMeeting(speakers: engine)
    let id = try await add(meeting(), to: library, atMost: 3).id
    try await wait { library.entries[0].speakers == .done }

    for library in [library, openLibrary()] {
      #expect(library.entries[0].options == detecting(atMost: 3))
      #expect(library.labelling(of: id)?.speakerLimit == 3)
      #expect(numbers(of: id, in: library) == asThree)
    }
    let chosen = try #require(library.labelling(of: id))
    let automatic = try library.limitSpeakers(to: nil, in: chosen, of: id)
    #expect(automatic?.speakerLimit == nil)
    #expect(numbers(of: id, in: library) == asSix)
    #expect(engine.searches.count == 3)
    // What is chosen in the list is no change to what was asked for.
    #expect(library.entries[0].options.speakerLimit == 3)

    try library.delete(id)
    let other = openMeeting()
    let plain = try await add(meeting("plain"), to: other, atMost: nil).id
    try await wait { !other.isUnderway }
    #expect(other.labelling(of: plain) == automatic)
  }

  /// Guard a shared Recording: its number outlasts the app and is saved to the Library with it,
  /// before its turn, while its Speakers are detected and after.
  @Test(arguments: [SpeakerState?.none, .detecting, .done])
  func keepsTheNumberOfASharedRecording(savedWhen state: SpeakerState?) async throws {
    defer { removeRoot() }
    let closed = openUnsaved(beside: openLibraryWithoutAModel())
    let id = try await share(meeting(), to: closed, options: detecting(atMost: 3)).id
    #expect(closed.recordings[0].options.speakerLimit == 3)

    let engine = Meeting.speakers(holding: true)
    let recognizer = FakeRecognizer(hearing: Meeting.segments, holdingFirstBlock: true)
    let library = openMeeting(hearing: recognizer, speakers: engine)
    let unsaved = openUnsaved(beside: library)
    #expect(try recording(id, in: unsaved).options == detecting(atMost: 3))
    if state == nil { _ = try await save(id, of: unsaved) }
    recognizer.letFirstBlockThrough()
    try await wait { engine.searches.count == 1 }
    if state == .detecting { _ = try await save(id, of: unsaved) }
    letThrough(engine)
    try await wait { isIdle(library, unsaved) }
    if state == .done {
      #expect(numbers(of: id, in: unsaved) == asThree)
      _ = try await save(id, of: unsaved)
    }

    for library in [library, openLibrary()] {
      #expect(try entry(id, in: library).options == detecting(atMost: 3))
      #expect(library.labelling(of: id)?.speakerLimit == 3)
      #expect(numbers(of: id, in: library) == asThree)
    }
  }

  /// Guard one that is saved before it is started and gets its number on the page of its Entry.
  @Test func labelsAnEntryThatWasNotStartedByTheNumber() async throws {
    defer { removeRoot() }
    let library = openMeeting()
    let unsaved = openUnsaved(beside: library)
    let id = try await shareOnly(meeting(), to: unsaved).id
    _ = try await save(id, of: unsaved)
    library.start(id, options: detecting(atMost: 3), tags: [])
    try await wait { !library.isUnderway }

    #expect(try entry(id, in: library).options.speakerLimit == 3)
    #expect(numbers(of: id, in: library) == asThree)
  }

  /// Guard a number that is left over from before Detect Speakers was turned off again: it isn't
  /// kept, and does not come back when the Speakers are asked for later.
  @Test(arguments: [true, false])
  func dropsTheNumberWithoutSpeakerDetection(whenShared isShared: Bool) async throws {
    defer { removeRoot() }
    let library = openMeeting()
    let unsaved = openUnsaved(beside: library)
    let options = TranscriptionOptions(detectsSpeakers: false, speakerLimit: 3)
    if isShared {
      let id = try await share(meeting(), to: unsaved, options: options).id
      #expect(unsaved.recordings[0].options == TranscriptionOptions())
      _ = try await save(id, of: unsaved)
    } else {
      _ = await library.add(try meeting(), options: options)
    }
    try await wait { isIdle(library, unsaved) }
    let id = library.entries[0].id
    #expect(library.entries[0].options == TranscriptionOptions())
    #expect(library.entries[0].speakers == nil)

    library.detectSpeakers(of: id)
    try await wait { !library.isUnderway }
    #expect(numbers(of: id, in: library) == asSix)
  }

  /// Guard a number that nobody can choose, which counts as Automatic wherever it comes from.
  @Test(arguments: [1, 11])
  func takesANumberOutsideTheRangeForAutomatic(limit: Int) async throws {
    defer { removeRoot() }
    let library = openMeeting()
    let id = try await add(meeting("new"), to: library, atMost: limit).id
    try await wait { !library.isUnderway }
    #expect(library.entries[0].options == detecting(atMost: nil))
    #expect(library.labelling(of: id)?.speakerLimit == nil)
    #expect(numbers(of: id, in: library) == asSix)
    try library.delete(id)

    let later = try await keepUnlabelled()
    let reopened = openMeeting()
    reopened.detectSpeakers(of: later, atMost: limit)
    try await wait { !reopened.isUnderway }
    #expect(reopened.entries[0].options == detecting(atMost: nil))
    #expect(numbers(of: later, in: reopened) == asSix)
  }

  // MARK: - Trying again

  /// Guard trying again, which does not ask for the number once more, also after a restart.
  @Test(arguments: [SpeakerState.failed, .cancelled, .interrupted])
  func triesAgainWithTheNumberChosenBefore(_ state: SpeakerState) async throws {
    defer { removeRoot() }
    let id = try await keepUnlabelled()
    let held = Meeting.speakers(failing: state == .failed, holding: true)
    let closed = openMeeting(speakers: held)
    closed.detectSpeakers(of: id, atMost: 3)
    try await wait { held.searches.count == 1 }
    switch state {
    case .cancelled: closed.cancel(id)
    case .interrupted: scheduler.launch().onExpiry?()
    default: held.letThrough()
    }
    try await wait { closed.entries[0].speakers == state }
    if state != .failed { held.letThrough() }

    let library = openMeeting()
    #expect(library.entries[0].speakers == state)
    library.detectSpeakers(of: id)
    try await wait { !library.isUnderway }

    #expect(library.entries[0].speakers == .done)
    #expect(library.entries[0].options == detecting(atMost: 3))
    #expect(library.labelling(of: id)?.speakerLimit == 3)
    #expect(numbers(of: id, in: library) == asThree)
  }

  /// Guard a Transcription that fails before its Speakers are looked for.
  @Test func triesATranscriptionAgainWithTheNumber() async throws {
    defer { removeRoot() }
    let library = openMeeting(
      hearing: FakeRecognizer(hearing: Meeting.segments, failingFirstStream: true))
    let id = try await add(meeting(), to: library, atMost: 3).id
    try await wait { library.entries[0].state == .failed }
    library.tryAgain(id)
    try await wait { !library.isUnderway }

    #expect(numbers(of: id, in: library) == asThree)
  }

  // MARK: - On a finished Entry

  /// Guard a number that is chosen when the Speakers are asked for later. It is still there if the
  /// app is closed before its turn.
  @Test(arguments: [3, nil], [true, false])
  func detectsLaterByTheNumber(atMost limit: Int?, afterARestart isRestarted: Bool) async throws {
    defer { removeRoot() }
    let id = try await keepUnlabelled()
    let held = FakeRecognizer(hearing: segments, holdingFirstBlock: true)
    var library = openMeeting(hearing: held)
    let running = try await add(recording("running", level: 0.2), to: library).id
    for await _ in held.firstBlockHeld { break }
    library.detectSpeakers(of: id, atMost: limit)
    #expect(try entry(id, in: library).speakers == .waiting)
    let closed = library
    if isRestarted {
      library = openMeeting()
      _ = openUnsaved(beside: library)
    } else {
      held.letFirstBlockThrough()
    }
    try await wait { !library.isUnderway }

    #expect(try entry(id, in: library).options == detecting(atMost: limit))
    #expect(library.labelling(of: id)?.speakerLimit == limit)
    #expect(numbers(of: id, in: library) == (limit == nil ? asSix : asThree))
    #expect(library.labelling(of: running) == nil)
    if isRestarted {
      held.letFirstBlockThrough()
      try await wait { !closed.isUnderway }
    }
  }

  /// Guard Automatic where it is chosen: it is no wish for the number from before.
  @Test func takesAutomaticForAChoice() async throws {
    defer { removeRoot() }
    let failing = openMeeting(speakers: Meeting.speakers(failing: true))
    let id = try await add(meeting(), to: failing, atMost: 3).id
    try await wait { !failing.isUnderway }
    #expect(failing.entries[0].speakers == .failed)

    let library = openMeeting()
    library.detectSpeakers(of: id, atMost: nil)
    try await wait { !library.isUnderway }
    #expect(library.entries[0].options == detecting(atMost: nil))
    #expect(numbers(of: id, in: library) == asSix)
  }

  // MARK: - Adding the file of an Unsaved Recording

  /// Guard the options of someone who adds the file of a Recording that was shared before it has
  /// its text: their number is what counts, also if it is Automatic or they want no Speakers.
  @Test(
    arguments: [Holding.notStarted, .waiting, .running, .failed, .cancelled].map {
      ($0, TranscriptionOptions(detectsSpeakers: true, speakerLimit: 3))
    } + [
      (.running, TranscriptionOptions(detectsSpeakers: true)),
      (.running, TranscriptionOptions(detectsSpeakers: false, speakerLimit: 3)),
      (.failed, TranscriptionOptions(detectsSpeakers: true)),
      (.failed, TranscriptionOptions(detectsSpeakers: false, speakerLimit: 3)),
    ])
  func goesByTheNumberOfTheAddedFile(_ holding: Holding, _ options: TranscriptionOptions)
    async throws
  {
    defer { removeRoot() }
    let recognizer = FakeRecognizer(
      hearing: Meeting.segments, holdingFirstBlock: holding != .failed,
      failingFirstStream: holding == .failed)
    let library = openMeeting(hearing: recognizer)
    let unsaved = openUnsaved(beside: library)
    if holding == .waiting {
      _ = try await add(recording("running", level: 0.2), to: library)
    }
    let id = try await shareOnly(meeting(), to: unsaved).id
    if holding != .notStarted {
      unsaved.start(id, options: detecting(atMost: 2), tags: [])
    }
    switch holding {
    case .notStarted: break
    case .waiting, .running: for await _ in recognizer.firstBlockHeld { break }
    case .failed: try await wait { unsaved.recordings[0].state == .failed }
    case .cancelled:
      for await _ in recognizer.firstBlockHeld { break }
      unsaved.cancel(id)
      try await wait { unsaved.recordings[0].state == .cancelled }
    }

    _ = await library.add(try meeting("same"), options: options)
    recognizer.letFirstBlockThrough()
    try await wait { isIdle(library, unsaved) }

    let kept = options.detectsSpeakers ? options : TranscriptionOptions()
    #expect(try entry(id, in: library).options == kept)
    #expect(library.labelling(of: id)?.speakerLimit == kept.speakerLimit)
    let expected =
      kept.speakerLimit != nil ? asThree : kept.detectsSpeakers ? asSix : []
    #expect(numbers(of: id, in: library) == expected)
  }

  /// Guard one that got its text while the person was choosing: a number still counts, since its
  /// Speakers are yet to be told apart, and the number from before does if there is none, which
  /// nobody was asked for any more.
  @Test(arguments: [3, nil], [false, true])
  func goesByTheNumberOfTheAddedFileOnceItsTextIsThere(
    atMost limit: Int?, afterAFailure hasFailed: Bool
  ) async throws {
    defer { removeRoot() }
    let engine = Meeting.speakers(failing: hasFailed, holding: true)
    let library = openMeeting(speakers: engine)
    let unsaved = openUnsaved(beside: library)
    let former = limit == nil ? 3 : 2
    let id = try await share(meeting(), to: unsaved, options: detecting(atMost: former)).id
    try await wait { engine.searches.count == 1 }
    if hasFailed {
      letThrough(engine)
      try await wait { isIdle(library, unsaved) }
    }
    _ = await library.add(try meeting("same"), options: detecting(atMost: limit))
    letThrough(engine)
    try await wait { isIdle(library, unsaved) }

    #expect(try entry(id, in: library).speakers == (hasFailed ? .failed : .done))
    var labelled = library
    if hasFailed {
      labelled = openMeeting()
      labelled.detectSpeakers(of: id)
      try await wait { !labelled.isUnderway }
    }
    #expect(try entry(id, in: labelled).options.speakerLimit == 3)
    #expect(numbers(of: id, in: labelled) == asThree)
  }

  /// Guard one that has its Speakers, whose number is that of the list by now, and one for whose
  /// Speakers nobody asked.
  @Test(arguments: [true, false])
  func leavesTheSpeakersThatAreThereWhenItsFileIsAdded(labelled isLabelled: Bool) async throws {
    defer { removeRoot() }
    let library = openMeeting()
    let unsaved = openUnsaved(beside: library)
    let options = isLabelled ? detecting(atMost: 3) : TranscriptionOptions()
    let id = try await share(meeting(), to: unsaved, options: options).id
    try await wait { isIdle(library, unsaved) }
    let labelling = unsaved.labelling(of: id)

    _ = await library.add(try meeting("same"), options: detecting(atMost: 2))

    #expect(!library.isUnderway)
    #expect(try entry(id, in: library).options == options)
    #expect(library.labelling(of: id) == labelling)
    #expect(numbers(of: id, in: library) == (isLabelled ? asThree : []))
  }
}
