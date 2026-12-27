import Foundation
import TamlilCore
import Testing

@testable import Tamlil

/// Specify the credits that the licences of the models require the app to carry.
@Suite struct ModelCreditTests {
  /// Guard the credit against naming a model other than the one that ships.
  ///
  /// The fetch script is what decides which model the app carries, so a
  /// credit that drifts from it attributes the Transcripts to the wrong work.
  @Test func namesTheModelThatTheFetchScriptObtains() throws {
    let repository = try #require(try FetchScript.setting("REPOSITORY"))
    let parts = repository.split(separator: "/").map(String.init)
    try #require(parts.count == 2, "Expected an <owner>/<name> repository, got \(repository)")

    // The name separates owner from name with a space, where the
    // repository separates them with a slash, so the two are read apart.
    #expect(ModelCredit.speechModel.name == parts.joined(separator: " "))
    #expect(ModelCredit.speechModel.page.absoluteString == "https://huggingface.co/\(repository)")
  }

  /// Guard the credit of the summary model against naming another than the one that is
  /// downloaded.
  @Test func namesTheSummaryModelThatIsDownloaded() {
    let repository = PinnedModel.summary.id.repository
    #expect(ModelCredit.summaryModel.name == repository.replacing("/", with: " "))
    #expect(
      ModelCredit.summaryModel.page.absoluteString == "https://huggingface.co/\(repository)")
    #expect(ModelCredit.summaryModel.licence == "Apache 2.0")
  }

  /// Guard the two lines of the About page that credit the model, so that the licence, and
  /// not only the model, stays named on the screen.
  @Test func readsAsTheLicenceRequires() {
    #expect(ModelCredit.speechModel.name == "ivrit-ai zipformer2-66m-streaming-he")
    #expect(ModelCredit.speechModel.licence == "CC-BY-4.0")
  }
}
