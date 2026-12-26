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
///
/// The tests run one after another because one stalls a thread of the
/// concurrency pool inside the closure that makes the model: run together on
/// a machine with few cores, they could stall every thread at once.
@MainActor
@Suite(.serialized) struct ModelLoaderTests {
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

  /// Guard what a caller that needs the model itself, and not merely a
  /// status to show, depends on: asked while a load is already running,
  /// `load()` waits for it instead of returning with nothing obtained yet.
  ///
  /// The Shortcuts Action is such a caller, and the app's screen starts a
  /// load the moment it appears, so the two overlap whenever a shortcut runs
  /// while Tamlil is still starting up.
  @Test func waitsForALoadAlreadyRunningRatherThanReturningWithNoModel() async {
    let (underway, announceUnderway) = AsyncStream.makeStream(of: Void.self)
    let gate = DispatchSemaphore(value: 0)
    let loader = ModelLoader {
      announceUnderway.yield()
      gate.wait()
      return FakeModel()
    }

    let first = Task { await loader.load() }
    for await _ in underway { break }
    let second = Task { @MainActor in
      await loader.load()
      return loader.model
    }
    // Released from elsewhere and a little later, so that a `load()` which
    // waits is free to finish, while one that returns early is caught
    // holding no model.
    let release = Task.detached {
      try? await Task.sleep(for: .milliseconds(100))
      gate.signal()
    }

    #expect(await second.value == FakeModel())
    await first.value
    await release.value
  }

  /// Guard the notice on the Library, which has to say why nothing starts and to go
  /// away by itself once the model is there.
  @Test func hasANoticeUntilTheModelIsLoaded() {
    #expect(ModelStatus.loading.notice == "Loading the speech model…")
    #expect(ModelStatus.failed.notice == "The speech model couldn't be loaded.")
    #expect(ModelStatus.loaded.notice == nil)
  }

  /// Guard the few words beside "Status" on the About page, which have to say the
  /// same as the notice.
  @Test func saysInAWordOrTwoHowTheModelStands() {
    #expect(ModelStatus.loading.label == "Loading…")
    #expect(ModelStatus.loaded.label == "Loaded")
    #expect(ModelStatus.failed.label == "Couldn't be loaded")
  }
}
