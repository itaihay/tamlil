import Foundation
import Testing
import os

import TamlilCore

/// Specify how the Line runs Transcriptions with more than one speech model.
@MainActor
@Suite(.serialized) final class SeveralModelsInLineTests {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private let small = ModelID(repository: "owner/small", commit: "1", variant: "int8")
  private let large = ModelID(repository: "owner/large", commit: "1", variant: "f16")

  /// The models that were loaded, in order.
  private var loaded: [ModelID] = []

  /// How many were in memory when each was asked for.
  private var inMemory: [Int] = []

  /// The recognizers that were made, for as long as somebody holds them.
  private var recognizers: [WeakRecognizer] = []

  private struct WeakRecognizer { weak var recognizer: FakeRecognizer? }

  deinit { try? FileManager.default.removeItem(at: root) }

  private func recording() throws -> URL {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let written = try writeRecording(
      channels: [[Float](repeating: 0.1, count: 8_000)], sampleRate: 16_000)
    let file = root.appending(path: written.lastPathComponent)
    try FileManager.default.moveItem(at: written, to: file)
    return file
  }

  /// Make a Line whose recognizers hear the name of their model, except that of `failing`,
  /// which cannot be loaded.
  private func makeLine(
    current: @escaping @MainActor () -> ModelID, failing: ModelID? = nil,
    speakers: FakeSpeakers? = nil
  ) -> Line<FakeRecognizer> {
    Line(speakers: speakers, model: current) { [unowned self] model in
      inMemory.append(recognizers.count { $0.recognizer != nil })
      loaded.append(model)
      if model == failing { throw TranscriptionFailure.modelFailed }
      let recognizer = FakeRecognizer(
        hearing: [Segment(start: 0.1, end: 0.2, text: model.repository)])
      recognizers.append(WeakRecognizer(recognizer: recognizer))
      return Transcriber(recognizer: recognizer)
    }
  }

  private func text(_ transcription: Transcription) async -> String? {
    guard case .finished(let transcribed) = await transcription.ending else { return nil }
    return transcribed.transcript.text(includingTimestamps: false)
  }

  /// Guard the choice: a Transcription keeps to the model that was chosen when it was asked
  /// for, unless it is asked for with another.
  @Test func keepsToTheModelThatWasChosen() async throws {
    var chosen = small
    let line = makeLine(current: { chosen })
    let first = line.transcribe(try recording(), .atEnd, for: .screen)
    chosen = large
    let second = line.transcribe(try recording(), .atEnd, for: .screen)
    let third = line.transcribe(try recording(), .atEnd, for: .screen, with: small)
    #expect(line.isTranscribing(with: large))

    #expect(await text(first) == "owner/small")
    #expect(await text(second) == "owner/large")
    #expect(await text(third) == "owner/small")
    #expect(!line.isTranscribing(with: large))
  }

  /// Guard the memory: a large model is loaded once for all that follow each other, never
  /// beside another, and is gone when nothing is left to do.
  @Test func holdsOneModelAtATimeAndNoneAtTheEnd() async throws {
    let line = makeLine(current: { [large] in large })
    let works = [
      line.transcribe(try recording(), .atEnd, for: .screen),
      line.transcribe(try recording(), .atEnd, for: .screen),
      line.transcribe(try recording(), .atEnd, for: .screen, with: small),
    ]
    for work in works { _ = await work.ending }

    #expect(loaded == [large, small])
    #expect(inMemory == [0, 0])
    for _ in 0..<200 where recognizers.contains(where: { $0.recognizer != nil }) {
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(recognizers.allSatisfy { $0.recognizer == nil })
  }

  /// Guard the memory while Speakers are detected, for which there may be too little beside a large
  /// speech model.
  @Test func holdsNoSpeechModelWhileSpeakersAreDetected() async throws {
    let speakers = FakeSpeakers(holding: true)
    let line = makeLine(current: { [large] in large }, speakers: speakers)
    let first = line.transcribe(
      try recording(), .atEnd, for: .shortcut, speakers: SpeakerRequest(isOn: true))
    let second = line.transcribe(try recording(), .atEnd, for: .shortcut)
    for _ in 0..<400 where speakers.searches.isEmpty {
      try await Task.sleep(for: .milliseconds(5))
    }
    #expect(speakers.searches.count == 1)
    #expect(recognizers.allSatisfy { $0.recognizer == nil })
    speakers.letThrough()

    _ = await first.ending
    #expect(await text(second) == "owner/large")
    #expect(inMemory == [0, 0])
  }

  /// Guard a model that cannot be loaded: only what is to be made with it fails, and says why.
  @Test func failsOnlyWhatNeedsAModelThatCannotBeLoaded() async throws {
    let line = makeLine(current: { [small] in small }, failing: large)
    let failing = [
      line.transcribe(try recording(), .atEnd, for: .screen, with: large),
      line.transcribe(try recording(), .atEnd, for: .shortcut, with: large),
    ]
    let other = line.transcribe(try recording(), .atEnd, for: .screen)

    for work in failing {
      guard case .failed(let failure) = await work.ending else {
        Issue.record("It did not fail.")
        continue
      }
      #expect(failure == .modelFailed)
    }
    #expect(await text(other) == "owner/small")
  }
}

/// Hear nothing before `finish`, as a recognizer that hears long stretches, and then half of it
/// at a time.
private struct LateRecognizer: Recognizer, Sendable {
  struct Stream: RecognizerStream {
    var unheard = 0
    var liveText: LiveText { LiveText() }

    mutating func accept(_ block: Block, advance: (Int) -> Void) {
      unheard += block.samples.count
    }

    mutating func finish(advance: (Int) -> Void) -> [Segment] {
      let total = unheard
      advance(total / 2)
      // It never goes back.
      advance(total)
      unheard = 0
      return []
    }
  }

  func makeStream(helpedBy words: [String]) -> Stream { Stream() }
}

/// Specify the progress with a recognizer that hears long stretches at once.
@Suite struct LateRecognizerTests {
  /// Guard the bar: it does not run ahead of what was recognized, and never goes back.
  @Test func reportsOnlyWhatWasHeard() async throws {
    let recording = try writeRecording(
      channels: [[Float](repeating: 0.1, count: 48_000)], sampleRate: 16_000)
    defer { try? FileManager.default.removeItem(at: recording) }
    let reported = OSAllocatedUnfairLock<[Double]>(initialState: [])

    _ = try await Transcriber(recognizer: LateRecognizer()).transcribe(recording) { fraction in
      reported.withLock { $0.append(fraction) }
    }

    // Half of what was taken in, of which a third is the silence after the Recording.
    let fractions = reported.withLock { $0 }
    #expect(fractions.prefix(3) == [0, 0, 0])
    #expect(fractions.contains { abs($0 - 0.25) < 0.01 })
    #expect(fractions == fractions.sorted())
  }
}
