import Foundation
import Testing

@testable import Tamlil

/// Specify the credit that the speech model's CC-BY-4.0 licence requires the
/// app to carry.
@Suite struct ModelCreditTests {
  /// Guard the credit against naming a model other than the one that ships.
  ///
  /// The fetch script is what decides which model the app carries, so a
  /// credit that drifts from it attributes the Transcripts to the wrong work.
  @Test func namesTheModelThatTheFetchScriptObtains() throws {
    let script = try String(contentsOf: Self.fetchScript, encoding: .utf8)
    let repository = try #require(Self.setting("REPOSITORY", in: script))
    let parts = repository.split(separator: "/").map(String.init)
    try #require(parts.count == 2, "Expected an <owner>/<name> repository, got \(repository)")

    // The notice separates owner from name with a space, where the
    // repository separates them with a slash, so the two are read apart.
    #expect(parts.allSatisfy(ModelCredit.speechModel.notice.contains))
    #expect(ModelCredit.speechModel.page.absoluteString == "https://huggingface.co/\(repository)")
  }

  /// Guard the wording that issue #10 settled on, so that the licence, and
  /// not only the model, stays named on the screen.
  @Test func readsAsTheLicenceRequires() {
    #expect(
      ModelCredit.speechModel.notice
        == "Speech model: ivrit-ai zipformer2-66m-streaming-he, CC-BY-4.0")
  }

  /// The fetch script, reached from this file so that the test reads the
  /// same checkout the app is built from.
  private static let fetchScript = URL(filePath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appending(path: "scripts/fetch-model.sh")

  /// Return the value of the shell assignment `readonly <name>="<value>"`,
  /// or `nil` when the script holds no such line.
  private static func setting(_ name: String, in script: String) -> String? {
    script.split(separator: "\n")
      .first { $0.hasPrefix("readonly \(name)=") }?
      .split(separator: "\"")
      .dropFirst().first
      .map(String.init)
  }
}
