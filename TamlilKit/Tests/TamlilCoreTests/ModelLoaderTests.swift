import Foundation
import Testing

@testable import TamlilCore

/// Stand-in for a loaded speech model.
private struct FakeModel: Sendable, Equatable {}

/// Stand-in for whatever makes a speech model unusable.
private struct FakeFailure: Error {}

/// Count how often a model was made, from whichever thread made it.
private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var value = 0

  /// Record one more model having been made.
  func increment() {
    lock.withLock { value += 1 }
  }

  /// The number of models made so far.
  var count: Int {
    lock.withLock { value }
  }
}

/// Specify what the screen is told as the speech model is obtained.
@MainActor
@Suite struct ModelLoaderTests {
  /// Guard the wording shown while the launch-time load is still running.
  @Test func saysTheModelIsLoadingBeforeLoadFinishes() {
    let loader = ModelLoader { FakeModel() }

    #expect(loader.status == .loading)
    #expect(loader.status.message == "Loading the speech model…")
  }

  /// Guard the success wording, and that the model stays available for use.
  @Test func saysTheModelLoadedAndKeepsItOnceLoadSucceeds() async {
    let loader = ModelLoader { FakeModel() }

    await loader.load()

    #expect(loader.status.message == "The speech model loaded.")
    #expect(loader.model == FakeModel())
  }

  /// Guard the failure wording that the initial-app issue settled on.
  @Test func saysTheModelCouldNotBeLoadedWhenLoadFails() async {
    let loader = ModelLoader<FakeModel> { throw FakeFailure() }

    await loader.load()

    #expect(loader.status.message == "The speech model couldn't be loaded.")
    #expect(loader.model == nil)
  }

  /// Guard against a screen that reappears paying for a second copy of the
  /// model's weights.
  @Test func makesTheModelOnlyOnceHoweverOftenLoadIsAsked() async {
    let made = Counter()
    let loader = ModelLoader {
      made.increment()
      return FakeModel()
    }

    await loader.load()
    await loader.load()

    #expect(made.count == 1)
  }
}
