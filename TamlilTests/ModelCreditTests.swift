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

  /// Guard the two lines of the About page that credit the model, so that the licence, and
  /// not only the model, stays named on the screen.
  @Test func readsAsTheLicenceRequires() {
    #expect(ModelCredit.speechModel.name == "ivrit-ai zipformer2-66m-streaming-he")
    #expect(ModelCredit.speechModel.licence == "CC-BY-4.0")
  }

  /// Guard the credit of the speaker models, both on the About page and on that of a Transcript.
  @Test func creditsTheSpeakerModels() throws {
    #expect(ModelCredit.segmentationModel.name == "pyannote segmentation 3.0")
    #expect(ModelCredit.segmentationModel.licence == "MIT License, copyright 2022 CNRS")
    #expect(ModelCredit.embeddingModel.name == "WeSpeaker VoxCeleb ResNet34")
    #expect(ModelCredit.embeddingModel.licence == "CC-BY-4.0")
    #expect(
      SpeakerModels.bundled.credit
        == "Speakers detected with pyannote segmentation 3.0 and WeSpeaker VoxCeleb ResNet34")
  }

  /// Guard what the MIT licence asks for: that its text goes along with the model.
  @Test func carriesTheLicenceOfTheSegmentationModel() throws {
    let file = try #require(
      Bundle.main.url(forResource: "speaker-segmentation-LICENSE", withExtension: "txt"))
    let licence = try String(contentsOf: file, encoding: .utf8)
    #expect(licence.contains("Copyright (c) 2022 CNRS"))
    #expect(licence.contains("Permission is hereby granted"))
  }
}
