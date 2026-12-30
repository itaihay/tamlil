import Foundation
import Testing

@testable import TamlilCore

/// Specify how the English words of Tags come to be written in Hebrew letters.
///
/// They are part of `LibraryTests` for the reasons `LibraryFoldersTests.swift` gives.
extension LibraryTests {
  /// Hold what writes at the moment, for a summary model to arrive later.
  @MainActor private final class Model { var writer: FakeWriter? }

  private var tagsFile: URL { root.appending(path: "Library/Tags.json") }

  /// Return a writer that spells the words it knows, and answers any other with that word.
  private func speller(
    _ spellings: [String: String] = ["fireball": "פיירבול\nפיירבל", "hex": "הקס"],
    holding: Bool = false
  ) -> FakeWriter {
    FakeWriter(writing: "סיכום", noting: { spellings[$0] ?? $0 }, holding: holding)
  }

  private func openLibrary(
    hearing recognizer: FakeRecognizer, writingWith writer: FakeWriter
  ) -> Library<FakeRecognizer> {
    Library(
      directory: root.appending(path: "Library"),
      line: Line(scheduler: scheduler) { Transcriber(recognizer: recognizer) },
      writer: { writer })
  }

  /// Guard the point of it all: a Tag that is saved with an English word gets its spellings, which
  /// are kept, and which help beside the other words. The person's line stays.
  @Test func spellsTheEnglishWordsOfATag() async throws {
    defer { removeRoot() }
    let writer = speller()
    let recognizer = FakeRecognizer(hearing: segments)
    let library = openLibrary(hearing: recognizer, writingWith: writer)
    let tag = try library.makeTag(named: "Game", words: "fireball\nביהולדר")
    #expect(!library.isUnderway)
    #expect(library.aheadCount == 0)
    try await wait { !library.spellings(of: tag.id).isEmpty }

    for library in [library, openLibraryWithoutAModel()] {
      #expect(library.words(of: tag.id) == ["fireball", "ביהולדר"])
      #expect(library.spellings(of: tag.id) == ["fireball": ["פיירבול", "פיירבל"]])
    }
    #expect(writer.requests.map(\.text) == ["fireball"])
    #expect(writer.requests.map(\.template) == [.spelling])

    _ = await library.add(
      try recording("session"), options: TranscriptionOptions(), tags: [tag.id])
    try await wait { !library.isUnderway }
    #expect(recognizer.wordsOfStreams == [["fireball", "פיירבול", "פיירבל", "ביהולדר"]])
    let forms = WordForms.all(
      of: recognizer.wordsOfStreams[0], in: Set("אבגדהוזחטיכלמנסעפצקרשת ".unicodeScalars))
    #expect(forms.contains("הפיירבול"))
  }

  /// Guard a phone without the summary model: the words wait, also through a restart, and are
  /// written once there is one.
  @Test func spellsOnceThereIsAModel() async throws {
    defer { removeRoot() }
    let tag = try openLibraryWithoutAModel().makeTag(named: "Game", words: "fireball")
    let model = Model()
    let library = Library<FakeRecognizer>(
      directory: root.appending(path: "Library"),
      line: Line { throw TranscriptionFailure.modelUnavailable }, writer: { model.writer })
    library.spellWords()
    try await Task.sleep(for: .milliseconds(50))
    #expect(library.spellings(of: tag.id).isEmpty)

    model.writer = speller()
    library.spellWords()
    library.spellWords()
    try await wait { !library.spellings(of: tag.id).isEmpty }
    library.spellWords()
    try await Task.sleep(for: .milliseconds(50))
    #expect(model.writer?.requests.count == 1)
  }

  /// Guard what the person changes, which stays, whatever becomes of the other words. A word that
  /// is changed is spelled anew, and one that is gone takes its spellings along.
  @Test func keepsWhatThePersonChanges() async throws {
    defer { removeRoot() }
    let writer = speller()
    let library = openLibrary(writingWith: writer)
    let tag = try library.makeTag(named: "Game", words: "fireball\nhex")
    try await wait { library.spellings(of: tag.id).count == 2 }

    try library.setWords(
      "fireball\nhex", of: tag.id, spellings: ["fireball": "פיירבולל\n", "hex": " "])
    let changed = ["fireball": ["פיירבולל"], "hex": []]
    #expect(library.spellings(of: tag.id) == changed)
    #expect(library.helpfulWords(of: tag.id) == ["fireball", "פיירבולל", "hex"])
    try library.setWords("fireball\nhex\nקוסם", of: tag.id)
    #expect(library.spellings(of: tag.id) == changed)
    #expect(openLibraryWithoutAModel().spellings(of: tag.id) == changed)

    try library.setWords("fireball", of: tag.id)
    #expect(library.spellings(of: tag.id) == ["fireball": ["פיירבולל"]])
    try library.setWords("hex", of: tag.id)
    try await wait { !library.spellings(of: tag.id).isEmpty }
    #expect(library.spellings(of: tag.id) == ["hex": ["הקס"]])
    #expect(writer.requests.map(\.text) == ["fireball", "hex", "hex"])
  }

  /// Guard an answer that is no spelling: the line stays as it was, and is not asked again.
  @Test func leavesALineAloneThatCannotBeSpelled() async throws {
    defer { removeRoot() }
    let writer = speller()
    let library = openLibrary(writingWith: writer)
    let tag = try library.makeTag(named: "Game", words: "unknown")
    try await wait { library.spellings(of: tag.id) == ["unknown": []] }

    #expect(library.helpfulWords(of: tag.id) == ["unknown"])
    library.spellWords()
    try await Task.sleep(for: .milliseconds(50))
    #expect(writer.requests.count == 1)
  }

  /// Guard a model that fails: nothing is kept, the other words are not tried with it, and all are
  /// when the app next comes to the foreground.
  @Test func triesAgainAfterTheModelFailed() async throws {
    defer { removeRoot() }
    let model = Model()
    let failing = FakeWriter(writing: nil, failing: SummaryFailure.modelNotLoaded)
    model.writer = failing
    let library = Library<FakeRecognizer>(
      directory: root.appending(path: "Library"),
      line: Line { throw TranscriptionFailure.modelUnavailable }, writer: { model.writer })
    let tag = try library.makeTag(named: "Game", words: "fireball\nhex")
    try await wait { failing.releases == 1 }
    #expect(failing.requests.count == 1)
    #expect(library.spellings(of: tag.id).isEmpty)

    model.writer = speller()
    library.spellWords()
    try await wait { library.spellings(of: tag.id).count == 2 }
  }

  /// Guard a word that is changed or taken away while it is being spelled, and one that two Tags
  /// have, which is spelled once for both.
  @Test func followsWordsThatChangeMeanwhile() async throws {
    defer { removeRoot() }
    let writer = speller(holding: true)
    let library = openLibrary(writingWith: writer)
    let one = try library.makeTag(named: "One", words: "fireball")
    let other = try library.makeTag(named: "Other", words: "fireball\nhex")
    let last = try library.makeTag(named: "Last", words: "fireball")
    for await _ in writer.held { break }
    try library.setWords("קוסם", of: one.id)
    try library.setWords("fireball", of: last.id, spellings: ["fireball": "שלי"])
    writer.letThrough()
    for await _ in writer.held { break }
    writer.letThrough()
    try await wait { library.spellings(of: other.id).count == 2 }

    #expect(library.spellings(of: one.id).isEmpty)
    #expect(library.spellings(of: last.id) == ["fireball": ["שלי"]])
    #expect(writer.requests.map(\.text) == ["fireball", "hex"])
  }

  /// Guard joining two Tags, which keeps the spellings of both.
  @Test func joinsTheSpellingsOfTwoTags() async throws {
    defer { removeRoot() }
    let library = openLibraryWithoutAModel()
    let one = try library.makeTag(named: "One", words: "fireball\nhex")
    let other = try library.makeTag(named: "Other", words: "fireball")
    try library.setWords(
      "fireball\nhex", of: one.id, spellings: ["fireball": "א", "hex": "ב"])
    try library.setWords("fireball", of: other.id, spellings: ["fireball": "ג"])

    try library.renameTag(one.id, to: "Other", joining: true)

    #expect(library.spellings(of: other.id) == ["fireball": ["ג"], "hex": ["ב"]])
  }

  /// Guard what is on people's phones: a list from before there were spellings is read, and its
  /// English words are spelled when the app is opened. The JSON is what that version wrote.
  @Test func spellsTheWordsOfAnEarlierVersion() async throws {
    defer { removeRoot() }
    try FileManager.default.createDirectory(
      at: tagsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    let saved = """
      {"formatVersion":1,"tags":[{"lastingID":"\(UUID().uuidString)","joinedIDs":[],\
      "tag":"Game","words":["fireball"]}]}
      """
    try Data(saved.utf8).write(to: tagsFile)

    let library = openLibrary(writingWith: speller())
    #expect(library.canKeepWords)
    let tag = try #require(library.tags.first)
    #expect(library.words(of: tag.id) == ["fireball"])
    library.spellWords()
    try await wait { library.spellings(of: tag.id) == ["fireball": ["פיירבול", "פיירבל"]] }
  }
}
