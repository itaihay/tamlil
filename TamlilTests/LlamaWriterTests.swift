import Foundation
import TamlilCore
import TamlilEngine
import Testing

@testable import Tamlil

/// Specify what the engine does with the models, which needs their files only for the last test.
@Suite(.serialized) struct LlamaWriterTests {
  private let request = SummaryRequest(text: "שלום", template: .current)

  private func writer(_ option: SummaryModelOption, in file: URL) -> LlamaWriter {
    LlamaWriter(
      model: option.model.id, file: file, templates: option.templates, mayUseGPU: { true })
  }

  /// Guard a file that is not there or is no model: the person is told, and nothing crashes.
  @Test(arguments: [nil, "not a model"])
  func saysThatAModelCannotBeLoaded(_ content: String?) async throws {
    let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).gguf")
    try content.map { try Data($0.utf8).write(to: file) }
    defer { try? FileManager.default.removeItem(at: file) }
    let writer = writer(.e4B, in: file)

    await #expect(throws: SummaryFailure.modelNotLoaded) { try await writer.canRead(request) }
    await #expect(throws: SummaryFailure.modelNotLoaded) {
      try await writer.write(request) { _ in }
    }
  }

  /// The folder that holds the files of the models, if the person running the tests has them.
  private static let models = ProcessInfo.processInfo.environment["SUMMARY_MODELS"]

  /// Guard the whole path with the real models: each writes a Hebrew Summary of the reference
  /// Recording that has the form its template asks for, and lets go of its memory.
  @Test(.enabled(if: models != nil), arguments: ["Gemma 4 E2B", "Gemma 4 E4B"])
  func summarizesTheReferenceRecording(_ name: String) async throws {
    let option = try #require(SummaryModelOption.all.first { $0.name == name })
    let file = URL(filePath: try #require(Self.models)).appending(path: option.model.files[0].path)
    let text = try String(
      contentsOf: #require(
        Bundle(for: Anchor.self).url(forResource: "reference", withExtension: "txt")),
      encoding: .utf8)
    let writer = writer(option, in: file)
    let request = SummaryRequest(text: text, template: option.templates.summary)

    #expect(try await writer.canRead(request))
    let summary = Summary.elements(of: try await writer.write(request) { _ in })
    await writer.release()

    let headings = summary.compactMap { if case .heading(let text) = $0 { text } else { nil } }
    #expect(headings.starts(with: ["תקציר", "עיקרי הדברים"]), "\(summary)")
    #expect(summary.contains { if case .item = $0 { true } else { false } }, "\(summary)")
    let letters = summary.map(\.text).joined().unicodeScalars.filter(\.properties.isAlphabetic)
    let hebrew = letters.count { ("א"..."ת").contains($0) }
    #expect(Double(hebrew) > 0.8 * Double(letters.count), "\(summary)")
    // For whoever runs it to read, since how good it is no test can tell.
    print("\(name) wrote: \(summary.map(\.text).joined(separator: "\n"))")
  }

  private final class Anchor {}
}
