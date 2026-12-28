import Foundation
import os

extension SummaryWriter {
  /// Write the Summary that `request` asks for, however long its text is.
  ///
  /// A text too long to be read at once is taken in parts, in order. Each part is noted,
  /// and the Summary is written from the notes, or from notes on the notes while those are
  /// too long as well. `report` never gets any of the notes.
  func summary(
    for request: SummaryRequest, following report: @escaping @Sendable (SummaryUpdate) -> Void
  ) async throws -> String {
    let progress = Progress(report)
    var request = request
    // Each round of notes takes most of what is left, since the rounds after it have less
    // to read.
    var done = 0.0
    while try await !canRead(request) {
      let end = done + (1 - done) * 0.9
      let parts = try await parts(of: request)
      var notes: [String] = []
      for (index, part) in parts.enumerated() {
        try Task.checkCancellation()
        let span = (end - done) / Double(parts.count)
        let start = done + span * Double(index)
        let note = try await write(part) {
          progress.advance(to: start + span * part.fraction(at: $0))
        }
        notes.append(note.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      let text = notes.filter { !$0.isEmpty }.joined(separator: "\n")
      // Otherwise this might never end.
      guard !text.isEmpty, text.count < request.text.count else {
        throw SummaryFailure.notWritten
      }
      request = request.reading(text)
      done = end
    }
    try Task.checkCancellation()
    return try await write(request) { [request, done] in
      progress.advance(to: done + (1 - done) * request.fraction(at: $0), text: $0.text)
    }
  }

  /// Divide the text of `request` into requests for notes, each as long as can be read at
  /// once.
  ///
  /// A part ends where a line does, and so where a Segment of a Transcript does. Only a
  /// line that is too long by itself, as a text from a shortcut may have, is divided
  /// between words.
  private func parts(of request: SummaryRequest) async throws -> [SummaryRequest] {
    func part(_ lines: some Sequence<String>) -> SummaryRequest {
      SummaryRequest(
        text: lines.joined(separator: "\n"), template: templates.notes,
        description: request.description)
    }

    var parts: [SummaryRequest] = []
    var rest = request.text.split(whereSeparator: \.isNewline).map(String.init)[...]
    while let line = rest.first {
      try Task.checkCancellation()
      guard try await canRead(part([line])) else {
        let words = line.split(whereSeparator: \.isWhitespace)
        guard words.count > 1 else { throw SummaryFailure.notWritten }
        let middle = words.count / 2
        rest.replaceSubrange(
          rest.startIndex...rest.startIndex,
          with: [words[..<middle], words[middle...]].map { $0.joined(separator: " ") })
        continue
      }
      // The most lines that fit, found by halving, since to measure a text may take a
      // while.
      var (fitting, tooMany) = (1, rest.count + 1)
      while tooMany - fitting > 1 {
        let middle = (fitting + tooMany) / 2
        if try await canRead(part(rest.prefix(middle))) {
          fitting = middle
        } else {
          tooMany = middle
        }
      }
      parts.append(part(rest.prefix(fitting)))
      rest = rest.dropFirst(fitting)
    }
    return parts
  }
}

extension SummaryRequest {
  /// Return how much of the work on it is done at `update`, from 0 to 1.
  ///
  /// The writing counts too, because the system ends a background task that seems to stand
  /// still. That it takes a fifth of the time is a guess.
  fileprivate func fraction(at update: WriterUpdate) -> Double {
    let written = Double(wordCount(update.text)) / Double(wordLimit)
    return 0.8 * min(max(update.fractionRead, 0), 1) + 0.2 * min(written, 1)
  }
}

/// Pass on how far a Summary is, never going back whatever order the reports come in.
///
/// A report from further back still counts for a little, because the system ends a background
/// task that seems to stand still. A model that starts over on the CPU sends hundreds of those
/// while it reads the text again, so each counts for very little.
private final class Progress: Sendable {
  private let furthest = OSAllocatedUnfairLock(initialState: 0.0)
  private let report: @Sendable (SummaryUpdate) -> Void

  init(_ report: @escaping @Sendable (SummaryUpdate) -> Void) { self.report = report }

  func advance(to fraction: Double, text: String = "") {
    // Reported with the lock held, or two reports at once could be passed on in the wrong order.
    furthest.withLock { furthest in
      // The end is when the Summary is there.
      let end = 0.99
      furthest =
        fraction < furthest ? furthest + (end - furthest) * 0.002 : min(fraction, end)
      report(SummaryUpdate(fraction: furthest, text: text))
    }
  }
}
