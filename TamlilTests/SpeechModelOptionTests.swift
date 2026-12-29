import Foundation
import TamlilCore
import Testing

@testable import Tamlil

/// Specify the speech models that a person can choose between.
@Suite struct SpeechModelOptionTests {
  /// Guard what is downloaded: ivrit.ai's model and what tells it where somebody speaks, each
  /// under the name that it is loaded by.
  @Test func pinsTheLargerModel() throws {
    let model = SpeechModelOption.largerModel
    #expect(model.files.map(\.name) == [SpeechModelOption.weights, SpeechModelOption.voices])
    #expect(model.id.repository == "ivrit-ai/whisper-large-v3-turbo-ggml")
    #expect(sizeText(Int(model.size)) == "1.6\u{A0}GB")
    #expect(model.files.allSatisfy { $0.sha256.count == 64 })
  }

  /// Guard telling the two apart by what a Transcript recorded of its model, in any version.
  @Test func namesAModelByAnyOfItsVersions() {
    let larger = ModelID(
      repository: SpeechModelOption.largerModel.id.repository, commit: "earlier", variant: "q5")
    #expect(SpeechModelOption.name(of: larger) == "Whisper large-v3 turbo")
    #expect(SpeechModelOption.name(of: .bundled) == "Zipformer")
    let unknown = ModelID(repository: "owner/other", commit: "1", variant: "")
    #expect(SpeechModelOption.name(of: unknown) == "other")
  }

  /// Guard the credit against naming another model than the one that is downloaded.
  @Test func creditsTheLargerModel() {
    let credit = ModelCredit.largerSpeechModel
    let repository = credit.name.replacing(" ", with: "/")
    #expect(SpeechModelOption.largerModel.id.repository == "\(repository)-ggml")
    #expect(credit.page.absoluteString == "https://huggingface.co/\(repository)")
    #expect(credit.licence == "Apache 2.0")
    #expect(ModelCredit.voiceModel.licence.hasPrefix("MIT"))
  }
}
