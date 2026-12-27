import Foundation
import TamlilCore
import TamlilEngine
import Testing

@testable import Tamlil

/// Specify the models that a person can choose to have Summaries written with.
@Suite struct SummaryModelOptionTests {
  /// Guard the default, which most people never change.
  @Test func offersTheLargerModelFirst() {
    #expect(SummaryModelOption.all.map(\.name) == ["Gemma 4 E4B", "Gemma 4 E2B"])
    #expect(sizeText(Int(SummaryModelOption.e4B.model.size)) == "4.2\u{A0}GB")
    #expect(sizeText(Int(SummaryModelOption.e2B.model.size)) == "2.6\u{A0}GB")
  }

  /// Guard each model against being another than the one that was compared and chosen, and its
  /// credit against naming another than the one that is downloaded.
  @Test(arguments: SummaryModelOption.all.map(\.name))
  func isTheModelThatWasCompared(_ name: String) throws {
    let option = try #require(SummaryModelOption.all.first { $0.name == name })
    let compared = try #require(try ComparisonScript.model(named: name))
    let file = try #require(option.model.files.first)
    let repository = option.model.id.repository

    #expect(option.model.files.count == 1)
    #expect(repository == compared["repository"])
    #expect(option.model.id.commit == compared["commit"])
    #expect(file.path == compared["file"])
    #expect(file.path.contains(option.model.id.variant))
    #expect(file.sha256 == compared["sha256"])
    #expect(option.credit.name == repository.replacing("/", with: " "))
    #expect(option.credit.page.absoluteString == "https://huggingface.co/\(repository)")
    #expect(option.credit.licence == compared["licence"])
  }

  /// Guard finding a model again by what a Summary or the phone's disk recorded of it, also
  /// when that was an earlier version.
  @Test func findsAModelByAnyOfItsVersions() {
    for option in SummaryModelOption.all {
      let earlier = ModelID(
        repository: option.model.id.repository, commit: "earlier", variant: "Q4")
      #expect(SummaryModelOption.option(for: earlier).name == option.name)
    }
  }
}

/// Specify what the engine does with the models, which needs their files only for the last test.
@Suite(.serialized) struct LlamaWriterTests {
  private let request = SummaryRequest(text: "שלום", template: .current)

  private func writer(_ option: SummaryModelOption, in file: URL) -> LlamaWriter {
    LlamaWriter(model: option.model.id, file: file, templates: option.templates)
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
    print("\(name) wrote: \(summary.map(\.text).joined(separator: "\n"))")
  }

  private final class Anchor {}
}

/// Read what `scripts/compare-summaries.py` pins, which the models were chosen from.
private enum ComparisonScript {
  /// Return the settings of the model called `name`, or `nil` if it is not on the shortlist.
  static func model(named name: String) throws -> [String: String]? {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let script = try String(
      contentsOf: root.appending(path: "scripts/compare-summaries.py"), encoding: .utf8)
    guard let start = script.range(of: "\"name\": \"\(name)\""),
      let end = script.range(of: "},", range: start.upperBound..<script.endIndex)
    else { return nil }
    let pairs = script[start.lowerBound..<end.lowerBound].split(separator: "\n").compactMap {
      line -> (String, String)? in
      let parts = line.split(separator: "\"").map(String.init)
      // What is before the key may be blank or nothing.
      let words = parts.filter { !$0.allSatisfy { " :,".contains($0) } }
      return words.count == 2 ? (words[0], words[1]) : nil
    }
    return Dictionary(uniqueKeysWithValues: pairs)
  }
}
