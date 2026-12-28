import Foundation
import TamlilCore
import Testing
import os

/// Specify how a text that is too long to be read at once is summarized, through the Line,
/// with a writer that reads only a few words at a time.
@MainActor
struct SummaryPartsTests {
  /// Eight Segments of three words each.
  let lines = (1...8).map { "שורה מספר \($0)" }

  func work(
    on text: String, by writer: FakeWriter, description: String? = nil
  ) -> SummaryWork {
    let line = Line<FakeRecognizer> { Transcriber(recognizer: FakeRecognizer()) }
    return line.summarize(
      SummaryRequest(text: text, template: .current, description: description), with: writer,
      .atEnd, for: .shortcut)
  }

  func isFinal(_ request: SummaryRequest) -> Bool { request.template == .current }

  @Test func readsAShortTextInOneGo() async {
    let writer = FakeWriter(writing: "סיכום", capacity: 24)
    let text = lines.joined(separator: "\n")

    #expect(await work(on: text, by: writer).ending == .finished("סיכום"))
    #expect(writer.requests == [SummaryRequest(text: text, template: .current)])
  }

  /// Guard the whole of a long text: every line is read once, in order and in one piece,
  /// and one Summary is written from the notes, as long as the text calls for.
  @Test func readsEveryLineOfALongTextOnce() async throws {
    let writer = FakeWriter(
      writing: "סיכום", capacity: 10, noting: { "רישום \($0.suffix(1))" })

    let work = work(
      on: lines.joined(separator: "\n"), by: writer, description: "פגישה")

    #expect(await work.ending == .finished("סיכום"))
    let parts = writer.requests.dropLast()
    #expect(parts.count > 1)
    #expect(!parts.contains(where: isFinal))
    #expect(parts.flatMap { $0.text.split(separator: "\n").map(String.init) } == lines)
    let final = try #require(writer.requests.last)
    #expect(isFinal(final))
    #expect(final.text == "רישום 3\nרישום 6\nרישום 8")
    #expect(writer.requests.allSatisfy { $0.description == "פגישה" })
  }

  /// Guard the length of a Summary made from notes, which are much shorter than the text.
  @Test func allowsAsManyWordsAsTheWholeTextCallsFor() async throws {
    let writer = FakeWriter(writing: "סיכום", capacity: 500, noting: { _ in "רישום" })
    let text = Array(repeating: "אחת שתיים שלוש", count: 300).joined(separator: "\n")

    _ = await work(on: text, by: writer).ending

    #expect(writer.requests.last?.wordLimit == 300)
  }

  /// Guard notes that are together still too long to be read at once.
  @Test func makesNotesOfNotesUntilTheyFit() async {
    let writer = FakeWriter(
      writing: "סיכום", capacity: 6, noting: { String($0.split(separator: "\n")[0]) })

    #expect(
      await work(on: lines.joined(separator: "\n"), by: writer).ending == .finished("סיכום"))
    // Eight lines, then four, then two.
    #expect(writer.requests.map(isFinal) == Array(repeating: false, count: 6) + [true])
  }

  @Test func givesUpWhenNotesGetNoShorter() async {
    let writer = FakeWriter(writing: "סיכום", capacity: 6)
    #expect(
      await work(on: lines.joined(separator: "\n"), by: writer).ending == .failed(.notWritten))
  }

  /// Guard a text from a shortcut that has no line breaks at all.
  @Test func dividesALineThatIsTooLongByItself() async {
    let writer = FakeWriter(writing: "סיכום", capacity: 6, noting: { _ in "רישום" })
    let text = lines.joined(separator: " ")

    #expect(await work(on: text, by: writer).ending == .finished("סיכום"))
    let read = writer.requests.dropLast().map(\.text).joined(separator: "\n")
    #expect(
      read.split(whereSeparator: \.isWhitespace) == text.split(whereSeparator: \.isWhitespace))
  }

  /// Guard the progress over all parts: it never goes back, it moves while something is
  /// written, and it is not at its end before the Summary is there.
  @Test func movesForwardOverAllParts() async {
    let writer = FakeWriter(
      writing: "סיכום",
      reporting: [
        WriterUpdate(fractionRead: 0.5), WriterUpdate(fractionRead: 1),
        WriterUpdate(fractionRead: 1, text: "רק חלק"), WriterUpdate(fractionRead: 0.5),
      ], capacity: 10, noting: { _ in "רישום" })

    let work = work(on: lines.joined(separator: "\n"), by: writer)
    var updates: [SummaryUpdate] = []
    for await update in work.updates { updates.append(update) }

    let fractions = updates.map(\.fraction)
    #expect(fractions == fractions.sorted())
    #expect(fractions[1] < fractions[2])
    // A model that starts over reads what it had read, and is not to seem to stand still.
    #expect(fractions[14] < fractions[15])
    #expect(fractions[0] < 0.2 && fractions.last! > 0.9 && fractions.last! < 1)
    // Three parts and the Summary, with four reports each.
    #expect(updates.count == 16)
    // The Summary itself is being written, and not only read for.
    #expect(fractions[13] < fractions[14])
  }
}
